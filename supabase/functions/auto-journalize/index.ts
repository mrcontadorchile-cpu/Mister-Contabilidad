// =============================================================
// Edge Function: auto-journalize
// Genera asientos contables automáticos desde:
//   - Documentos SII (tax_document_id)
//   - Eventos del ERP (erp_event_id)
//
// Input:  { tax_document_id?, erp_event_id?, company_id }
// Output: { journal_entry_id, success, error? }
// =============================================================

import { serve } from 'https://deno.land/std@0.177.0/http/server.ts'
import { createClient, SupabaseClient } from 'https://esm.sh/@supabase/supabase-js@2'

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
}

// ── Tipos ────────────────────────────────────────────────────

interface JournalizeRequest {
  tax_document_id?: string
  erp_event_id?: string
  company_id: string
}

interface JournalLine {
  account_id: string
  debit: number
  credit: number
  description?: string
}

interface AccountLookup {
  [code: string]: string  // code → id
}

// ── Lookup de cuentas ─────────────────────────────────────────

/** Carga el mapa code→id para las cuentas que se usan en asientos automáticos */
async function loadAccountMap(
  supabase: SupabaseClient,
  companyId: string
): Promise<AccountLookup> {
  const codesNeeded = [
    // Activo
    '1.1.1.1',  // Caja
    '1.1.3.1',  // Clientes Nacionales
    '1.1.6.1',  // IVA Crédito Fiscal
    '1.1.8.1',  // Mercaderías (Existencias)
    // Pasivo
    '2.1.1.1',  // Proveedores Nacionales
    '2.1.3.1',  // IVA Débito Fiscal
    '2.1.5.1',  // Honorarios por Pagar
    '2.1.6.1',  // Retención Honorarios por Pagar
    // Ingresos
    '4.1.1.1',  // Ventas Mercaderías
    // Costo
    '5.1.1.1',  // Costo de Ventas Mercaderías
    // Gastos
    '6.1.2.1',  // Honorarios Profesionales
    '6.1.5.6',  // Otros Gastos Generales (fallback para facturas de compra no categorizadas)
  ]

  const { data, error } = await supabase
    .from('conta.accounts')
    .select('id, code')
    .eq('company_id', companyId)
    .in('code', codesNeeded)

  if (error) throw new Error(`Error cargando cuentas: ${error.message}`)

  const map: AccountLookup = {}
  for (const row of data ?? []) {
    map[row.code] = row.id
  }
  return map
}

/** Retorna el id de una cuenta o lanza error descriptivo */
function accountId(map: AccountLookup, code: string): string {
  const id = map[code]
  if (!id) throw new Error(`Cuenta ${code} no encontrada en el plan de cuentas`)
  return id
}

// ── Obtener o crear período ───────────────────────────────────

async function getOrCreatePeriod(
  supabase: SupabaseClient,
  companyId: string,
  date: string   // YYYY-MM-DD
): Promise<string> {
  const [year, month] = date.split('-').map(Number)

  const { data: existing } = await supabase
    .from('conta.periods')
    .select('id, status')
    .eq('company_id', companyId)
    .eq('year', year)
    .eq('month', month)
    .single()

  if (existing) {
    if (existing.status === 'closed') {
      throw new Error(`El período ${month}/${year} está cerrado`)
    }
    return existing.id
  }

  const { data: created, error } = await supabase
    .from('conta.periods')
    .insert({ company_id: companyId, year, month, status: 'open' })
    .select('id')
    .single()

  if (error) throw new Error(`Error creando período: ${error.message}`)
  return created.id
}

// ── Obtener siguiente número de asiento ──────────────────────

async function getNextEntryNumber(
  supabase: SupabaseClient,
  companyId: string,
  year: number
): Promise<number> {
  const { data, error } = await supabase.rpc('conta.get_next_entry_number', {
    p_company_id: companyId,
    p_year: year,
  })
  if (error) throw new Error(`Error obteniendo correlativo: ${error.message}`)
  return data as number
}

// ── Crear asiento + líneas ────────────────────────────────────

async function createEntry(
  supabase: SupabaseClient,
  {
    companyId,
    periodId,
    year,
    date,
    glosa,
    type,
    sourceId,
    sourceModule,
    lines,
    systemUserId,
  }: {
    companyId: string
    periodId: string
    year: number
    date: string
    glosa: string
    type: string
    sourceId: string
    sourceModule: string
    lines: JournalLine[]
    systemUserId: string
  }
): Promise<string> {
  // Validar partida doble
  const totalDebit = lines.reduce((s, l) => s + l.debit, 0)
  const totalCredit = lines.reduce((s, l) => s + l.credit, 0)
  if (Math.abs(totalDebit - totalCredit) > 0.01) {
    throw new Error(
      `Asiento desbalanceado: DEBE ${totalDebit} ≠ HABER ${totalCredit}`
    )
  }

  const number = await getNextEntryNumber(supabase, companyId, year)

  const { data: entry, error: entryError } = await supabase
    .from('conta.journal_entries')
    .insert({
      company_id: companyId,
      period_id: periodId,
      number,
      date,
      glosa,
      type,
      source_id: sourceId,
      source_module: sourceModule,
      status: 'posted',   // auto-contabilizado directamente
      created_by: systemUserId,
    })
    .select('id')
    .single()

  if (entryError) throw new Error(`Error creando asiento: ${entryError.message}`)

  const linesPayload = lines.map(l => ({
    entry_id: entry.id,
    account_id: l.account_id,
    debit: l.debit,
    credit: l.credit,
    description: l.description ?? null,
  }))

  const { error: linesError } = await supabase
    .from('conta.journal_lines')
    .insert(linesPayload)

  if (linesError) throw new Error(`Error creando líneas: ${linesError.message}`)

  return entry.id
}

// ══════════════════════════════════════════════════════════════
// CONTABILIZACIÓN POR TIPO DE DOCUMENTO SII
// ══════════════════════════════════════════════════════════════

async function journalizeTaxDocument(
  supabase: SupabaseClient,
  documentId: string,
  companyId: string
): Promise<string> {
  // Cargar documento
  const { data: doc, error: docError } = await supabase
    .from('conta.tax_documents')
    .select('*')
    .eq('id', documentId)
    .single()

  if (docError || !doc) throw new Error('Documento no encontrado')
  if (doc.status === 'journalized') {
    throw new Error('El documento ya fue contabilizado')
  }

  const accounts = await loadAccountMap(supabase, companyId)
  const periodId = await getOrCreatePeriod(supabase, companyId, doc.date)
  const year = parseInt(doc.date.split('-')[0])
  const systemUserId = await getSystemUserId(supabase, companyId)

  let lines: JournalLine[] = []
  let entryType: string

  // ── Formato de fecha para glosa ──
  const [y, m, d] = doc.date.split('-')
  const dateLabel = `${d}/${m}/${y}`

  switch (doc.type) {
    // ──────────────────────────────────────────────────────
    // FACTURA DE COMPRA
    // DEBE  6.x.x.x  Gasto                 (neto)
    // DEBE  1.1.6.1  IVA Crédito Fiscal    (IVA 19%)
    // HABER 2.1.1.1  Proveedores           (total)
    // ──────────────────────────────────────────────────────
    case 'FACTURA_COMPRA': {
      entryType = 'SII_FACTURA'
      const gastoId = accountId(accounts, '6.1.5.6')  // Otros Gastos Generales por defecto
      const ivaCfId = accountId(accounts, '1.1.6.1')
      const provId  = accountId(accounts, '2.1.1.1')

      lines = [
        { account_id: gastoId, debit: doc.net_amount,   credit: 0,
          description: `Gasto F/C N°${doc.folio}` },
        { account_id: ivaCfId, debit: doc.tax_amount,   credit: 0,
          description: 'IVA Crédito Fiscal' },
        { account_id: provId,  debit: 0, credit: doc.total_amount,
          description: doc.name_counterpart },
      ]
      break
    }

    // ──────────────────────────────────────────────────────
    // FACTURA DE VENTA
    // DEBE  1.1.3.1  Clientes              (total)
    // HABER 4.1.1.1  Ventas                (neto)
    // HABER 2.1.3.1  IVA Débito Fiscal     (IVA)
    // ──────────────────────────────────────────────────────
    case 'FACTURA_VENTA': {
      entryType = 'SII_FACTURA'
      const clientesId = accountId(accounts, '1.1.3.1')
      const ventasId   = accountId(accounts, '4.1.1.1')
      const ivaDfId    = accountId(accounts, '2.1.3.1')

      lines = [
        { account_id: clientesId, debit: doc.total_amount, credit: 0,
          description: doc.name_counterpart },
        { account_id: ventasId,   debit: 0, credit: doc.net_amount,
          description: `Venta F/V N°${doc.folio}` },
        { account_id: ivaDfId,    debit: 0, credit: doc.tax_amount,
          description: 'IVA Débito Fiscal' },
      ]
      break
    }

    // ──────────────────────────────────────────────────────
    // BOLETA DE HONORARIOS
    // DEBE  6.1.2.1  Honorarios            (bruto)
    // HABER 2.1.5.1  Honorarios por Pagar  (líquido)
    // HABER 2.1.6.1  Retención por Pagar   (10.75%)
    // ──────────────────────────────────────────────────────
    case 'BOLETA_HONORARIO': {
      entryType = 'SII_HONORARIO'
      const honGastoId  = accountId(accounts, '6.1.2.1')
      const honPagarId  = accountId(accounts, '2.1.5.1')
      const retPagarId  = accountId(accounts, '2.1.6.1')

      const bruto    = doc.net_amount           // en BHE el bruto es el net_amount
      const retencion = doc.retention_amount
      const liquido   = bruto - retencion

      const [, mm] = doc.date.split('-')
      lines = [
        { account_id: honGastoId, debit: bruto,     credit: 0,
          description: `Hon. ${doc.name_counterpart} ${mm}/${y}` },
        { account_id: honPagarId, debit: 0, credit: liquido,
          description: 'Líquido a pagar' },
        { account_id: retPagarId, debit: 0, credit: retencion,
          description: 'Retención 10.75%' },
      ]
      break
    }

    // ──────────────────────────────────────────────────────
    // NOTA DE CRÉDITO (reversa de venta)
    // DEBE  4.1.1.1  Ventas                (neto)
    // DEBE  2.1.3.1  IVA Débito Fiscal     (IVA)
    // HABER 1.1.3.1  Clientes              (total)
    // ──────────────────────────────────────────────────────
    case 'NOTA_CREDITO': {
      entryType = 'SII_FACTURA'
      const ventasId   = accountId(accounts, '4.1.1.1')
      const ivaDfId    = accountId(accounts, '2.1.3.1')
      const clientesId = accountId(accounts, '1.1.3.1')

      lines = [
        { account_id: ventasId,   debit: doc.net_amount,   credit: 0,
          description: `N/C N°${doc.folio}` },
        { account_id: ivaDfId,    debit: doc.tax_amount,   credit: 0,
          description: 'IVA anulado' },
        { account_id: clientesId, debit: 0, credit: doc.total_amount,
          description: doc.name_counterpart },
      ]
      break
    }

    // ──────────────────────────────────────────────────────
    // NOTA DE DÉBITO (cargo adicional al cliente)
    // Igual que FACTURA_VENTA
    // ──────────────────────────────────────────────────────
    case 'NOTA_DEBITO': {
      entryType = 'SII_FACTURA'
      const clientesId = accountId(accounts, '1.1.3.1')
      const ventasId   = accountId(accounts, '4.1.1.1')
      const ivaDfId    = accountId(accounts, '2.1.3.1')

      lines = [
        { account_id: clientesId, debit: doc.total_amount, credit: 0,
          description: doc.name_counterpart },
        { account_id: ventasId,   debit: 0, credit: doc.net_amount,
          description: `N/D N°${doc.folio}` },
        { account_id: ivaDfId,    debit: 0, credit: doc.tax_amount,
          description: 'IVA Débito Fiscal' },
      ]
      break
    }

    default:
      throw new Error(`Tipo de documento no soportado: ${doc.type}`)
  }

  // Filtrar líneas con monto 0 (ej: honorarios sin IVA)
  lines = lines.filter(l => l.debit > 0 || l.credit > 0)

  const glosa = buildGlosa(doc)
  const entryId = await createEntry(supabase, {
    companyId,
    periodId,
    year,
    date: doc.date,
    glosa,
    type: entryType,
    sourceId: documentId,
    sourceModule: 'contabilidad',
    lines,
    systemUserId,
  })

  // Marcar documento como contabilizado
  await supabase
    .from('conta.tax_documents')
    .update({ status: 'journalized', journal_entry_id: entryId })
    .eq('id', documentId)

  return entryId
}

// ══════════════════════════════════════════════════════════════
// CONTABILIZACIÓN DESDE EVENTO ERP (Inventario)
// ══════════════════════════════════════════════════════════════

async function journalizeErpEvent(
  supabase: SupabaseClient,
  eventId: string,
  companyId: string
): Promise<string> {
  const { data: event, error } = await supabase
    .from('erp_events')
    .select('*')
    .eq('id', eventId)
    .single()

  if (error || !event) throw new Error('Evento ERP no encontrado')
  if (event.status === 'processed') throw new Error('El evento ya fue procesado')

  const accounts = await loadAccountMap(supabase, companyId)
  const payload = event.payload as Record<string, unknown>

  const date = (payload.date as string) ?? new Date().toISOString().slice(0, 10)
  const periodId = await getOrCreatePeriod(supabase, companyId, date)
  const year = parseInt(date.split('-')[0])
  const systemUserId = await getSystemUserId(supabase, companyId)

  let lines: JournalLine[] = []
  let glosa = ''
  const location = (payload.location_name as string) ?? 'Sin sucursal'
  const [, mm, dd] = date.split('-')
  const dateLabel = `${dd}/${mm}/${year}`

  switch (event.event_type) {
    // ──────────────────────────────────────────────────────
    // VENTA DESDE INVENTARIO
    // DEBE  1.1.1.1  Caja/Banco            (total con IVA)
    // HABER 4.1.1.1  Ventas                (neto)
    // HABER 2.1.3.1  IVA Débito Fiscal     (IVA)
    // ──────────────────────────────────────────────────────
    case 'venta': {
      const total     = (payload.total_amount as number) ?? 0
      const neto      = Math.round(total / 1.19)
      const iva       = total - neto

      lines = [
        { account_id: accountId(accounts, '1.1.1.1'), debit: total, credit: 0,
          description: 'Cobro venta' },
        { account_id: accountId(accounts, '4.1.1.1'), debit: 0, credit: neto,
          description: location },
        { account_id: accountId(accounts, '2.1.3.1'), debit: 0, credit: iva,
          description: 'IVA 19%' },
      ]
      glosa = `Venta POS ${location} ${dateLabel}`
      break
    }

    // ──────────────────────────────────────────────────────
    // COMPRA DESDE INVENTARIO
    // DEBE  1.1.8.1  Existencias           (neto)
    // DEBE  1.1.6.1  IVA Crédito Fiscal    (IVA)
    // HABER 2.1.1.1  Proveedores           (total)
    // ──────────────────────────────────────────────────────
    case 'compra': {
      const total  = (payload.total_amount as number) ?? 0
      const neto   = Math.round(total / 1.19)
      const iva    = total - neto

      lines = [
        { account_id: accountId(accounts, '1.1.8.1'), debit: neto, credit: 0,
          description: 'Mercaderías' },
        { account_id: accountId(accounts, '1.1.6.1'), debit: iva, credit: 0,
          description: 'IVA CF' },
        { account_id: accountId(accounts, '2.1.1.1'), debit: 0, credit: total,
          description: (payload.vendor_name as string) ?? 'Proveedor' },
      ]
      glosa = `Compra inventario ${location} ${dateLabel}`
      break
    }

    default:
      throw new Error(`Tipo de evento no soportado: ${event.event_type}`)
  }

  const entryId = await createEntry(supabase, {
    companyId,
    periodId,
    year,
    date,
    glosa,
    type: `INVENTARIO_${event.event_type.toUpperCase()}`,
    sourceId: eventId,
    sourceModule: 'inventario',
    lines,
    systemUserId,
  })

  // Marcar evento como procesado
  await supabase
    .from('erp_events')
    .update({ status: 'processed' })
    .eq('id', eventId)

  return entryId
}

// ── Helpers ───────────────────────────────────────────────────

function buildGlosa(doc: Record<string, unknown>): string {
  const [y, m, d] = (doc.date as string).split('-')
  const dateLabel = `${d}/${m}/${y}`

  switch (doc.type) {
    case 'FACTURA_COMPRA':
      return `F/C N°${doc.folio} ${doc.name_counterpart} ${dateLabel}`
    case 'FACTURA_VENTA':
      return `F/V N°${doc.folio} ${doc.name_counterpart} ${dateLabel}`
    case 'BOLETA_HONORARIO':
      return `Hon. ${doc.name_counterpart} ${m}/${y}`
    case 'NOTA_CREDITO':
      return `N/C N°${doc.folio} ${doc.name_counterpart} ${dateLabel}`
    case 'NOTA_DEBITO':
      return `N/D N°${doc.folio} ${doc.name_counterpart} ${dateLabel}`
    default:
      return `Doc. N°${doc.folio} ${dateLabel}`
  }
}

/** Obtiene el UUID del primer superadmin de la empresa (para created_by) */
async function getSystemUserId(
  supabase: SupabaseClient,
  companyId: string
): Promise<string> {
  const { data } = await supabase
    .from('user_profiles')
    .select('id')
    .eq('company_id', companyId)
    .limit(1)
    .single()

  if (!data?.id) throw new Error('No se encontró usuario para la empresa')
  return data.id
}

// ── Handler principal ─────────────────────────────────────────

serve(async (req: Request) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: CORS })
  }

  try {
    const body: JournalizeRequest = await req.json()
    const { tax_document_id, erp_event_id, company_id } = body

    if (!company_id) {
      return new Response(
        JSON.stringify({ error: 'company_id requerido' }),
        { status: 400, headers: { ...CORS, 'Content-Type': 'application/json' } }
      )
    }

    if (!tax_document_id && !erp_event_id) {
      return new Response(
        JSON.stringify({ error: 'Se requiere tax_document_id o erp_event_id' }),
        { status: 400, headers: { ...CORS, 'Content-Type': 'application/json' } }
      )
    }

    const supabase = createClient(
      Deno.env.get('SUPABASE_URL')!,
      Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!
    )

    let journalEntryId: string

    if (tax_document_id) {
      journalEntryId = await journalizeTaxDocument(supabase, tax_document_id, company_id)
    } else {
      journalEntryId = await journalizeErpEvent(supabase, erp_event_id!, company_id)
    }

    return new Response(
      JSON.stringify({ journal_entry_id: journalEntryId, success: true }),
      { headers: { ...CORS, 'Content-Type': 'application/json' } }
    )
  } catch (e) {
    // Marcar documento/evento con error si falló
    console.error('[auto-journalize]', e)

    return new Response(
      JSON.stringify({ success: false, error: e.message }),
      { status: 500, headers: { ...CORS, 'Content-Type': 'application/json' } }
    )
  }
})
