// =============================================================
// Edge Function: sii-fetch-invoices
// Descarga documentos tributarios del SII para un período y
// los contabiliza automáticamente.
//
// Input:  { company_id, rut, clave_sii, year, month, type? }
// Output: { imported, journalized, skipped, errors[] }
// =============================================================

import { serve } from 'https://deno.land/std@0.177.0/http/server.ts'
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
import { DOMParser } from 'https://deno.land/x/deno_dom@v0.1.38/deno-dom-wasm.ts'

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
}

// ── Tipos ────────────────────────────────────────────────────

interface FetchRequest {
  company_id: string
  rut: string           // '78343698-1'
  clave_sii: string
  year: number
  month: number
  type?: 'FACTURA_COMPRA' | 'FACTURA_VENTA' | 'BOLETA_HONORARIO'
}

interface TaxDocumentInsert {
  company_id: string
  type: string
  folio: number
  date: string
  rut_counterpart: string
  name_counterpart: string
  net_amount: number
  tax_amount: number
  total_amount: number
  retention_amount: number
  status: string
  raw_xml: string | null
}

interface FetchResult {
  imported: number
  journalized: number
  skipped: number
  errors: string[]
}

// ── Helpers SII ───────────────────────────────────────────────

/** Normaliza RUT: '78.343.698-1' → '78343698-1' */
function normalizeRut(rut: string): string {
  return rut.replace(/\./g, '').trim()
}

/** Obtiene token semilla del SII */
async function getSeedToken(): Promise<string> {
  const res = await fetch(
    'https://zeusr.sii.cl/AUT2000/CAutenticacion/autenticar',
    { method: 'GET' }
  )
  if (!res.ok) throw new Error(`SII seed token error: ${res.status}`)
  const text = await res.text()
  const parser = new DOMParser()
  const doc = parser.parseFromString(text, 'text/xml')
  const semilla = doc?.querySelector('SEMILLA')?.textContent
  if (!semilla) throw new Error('No se pudo obtener semilla del SII')
  return semilla
}

/** Autentica en SII con RUT y clave → retorna token de sesión */
async function authenticate(rut: string, clave: string): Promise<string> {
  const rutNorm = normalizeRut(rut)
  const [rutNum, dv] = rutNorm.split('-')

  // 1. Obtener semilla
  const semilla = await getSeedToken()

  // 2. Construir XML de autenticación con semilla firmada
  // SII requiere firma digital del documento. Para autenticación con RUT+clave
  // se usa el endpoint alternativo de autenticación por contraseña.
  const authXml = `<?xml version="1.0" encoding="UTF-8"?>
<getToken>
  <item>
    <Semilla>${semilla}</Semilla>
  </item>
</getToken>`

  // Endpoint de autenticación por contraseña (para contribuyentes sin certificado)
  const formData = new URLSearchParams({
    'rutcntr': rutNum,
    'dvcntr': dv,
    'clave': clave,
    'referencia': '1',
  })

  const res = await fetch(
    'https://zeusr.sii.cl/AUT2000/CAutenticacion/autenticar',
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: formData.toString(),
    }
  )

  if (!res.ok) throw new Error(`SII auth error: ${res.status}`)

  // El token viene en las cookies de sesión
  const cookies = res.headers.get('set-cookie') ?? ''
  const tokenMatch = cookies.match(/TOKEN=([^;]+)/)
  if (!tokenMatch) {
    throw new Error('Credenciales SII incorrectas o autenticación fallida')
  }
  return tokenMatch[1]
}

// ── Descarga facturas de compra/venta ─────────────────────────

async function fetchFacturas(
  token: string,
  rut: string,
  year: number,
  month: number,
  tipo: 'compra' | 'venta'
): Promise<TaxDocumentInsert[]> {
  const monthPad = month.toString().padStart(2, '0')
  const rutNorm = normalizeRut(rut)

  const url = new URL('https://palena.sii.cl/cgi_dte/UF_BOL_A/RectoVuelto2.cgi')
  url.searchParams.set('rutEmpresa', rutNorm.split('-')[0])
  url.searchParams.set('dvEmpresa', rutNorm.split('-')[1])
  url.searchParams.set('tipoPeriodo', 'MES')
  url.searchParams.set('periodoDesde', `${year}${monthPad}01`)
  url.searchParams.set('periodoHasta', `${year}${monthPad}${daysInMonth(year, month)}`)
  url.searchParams.set('tipoDocumento', tipo === 'compra' ? '33,34,56,61' : '33,34,56,61')
  url.searchParams.set('accion', tipo === 'compra' ? 'COMPRA' : 'VENTA')
  url.searchParams.set('formato', 'XML')

  const res = await fetch(url.toString(), {
    headers: { Cookie: `TOKEN=${token}` },
  })

  if (!res.ok) throw new Error(`SII facturas error: ${res.status}`)

  const xml = await res.text()
  return parseFacturasXml(xml, tipo, rut)
}

function parseFacturasXml(
  xml: string,
  tipo: 'compra' | 'venta',
  companyRut: string
): TaxDocumentInsert[] {
  const parser = new DOMParser()
  const doc = parser.parseFromString(xml, 'text/xml')
  if (!doc) return []

  const docs: TaxDocumentInsert[] = []
  const docType = tipo === 'compra' ? 'FACTURA_COMPRA' : 'FACTURA_VENTA'

  // Iterar documentos en el XML del SII
  const items = doc.querySelectorAll('RCVITEM, MVITEM, DOCTOS DOCTOSITEM')

  for (const item of items) {
    try {
      const folio = parseInt(getText(item, 'FOLIO,NRODOC') ?? '0')
      if (!folio) continue

      const fechaStr = getText(item, 'FCHEMI,FECHA') ?? ''
      const rutCont = getText(item, 'RUTDOC,RUTEMP') ?? ''
      const nombreCont = getText(item, 'RAZSOC,RSCEMP') ?? 'Sin nombre'
      const neto = parseFloat(getText(item, 'MNTNET,MNTNETOITEM') ?? '0')
      const iva = parseFloat(getText(item, 'IVA,MNTIVA') ?? '0')
      const total = parseFloat(getText(item, 'MNTTOTAL,MNTBRUTOTOTAL') ?? '0')

      // Normalizar fecha YYYYMMDD → YYYY-MM-DD
      const date = normalizeDate(fechaStr)
      if (!date) continue

      docs.push({
        company_id: '',        // se rellena más abajo
        type: docType,
        folio,
        date,
        rut_counterpart: normalizeRut(rutCont),
        name_counterpart: nombreCont,
        net_amount: neto,
        tax_amount: iva,
        total_amount: total || neto + iva,
        retention_amount: 0,
        status: 'pending',
        raw_xml: item.outerHTML ?? null,
      })
    } catch (_) {
      // ignorar documento malformado
    }
  }

  return docs
}

// ── Descarga boletas de honorarios ───────────────────────────

async function fetchHonorarios(
  token: string,
  rut: string,
  year: number,
  month: number
): Promise<TaxDocumentInsert[]> {
  const rutNorm = normalizeRut(rut)
  const monthPad = month.toString().padStart(2, '0')

  const url = new URL(
    'https://www4.sii.cl/bolHonoresSiiInternetInternet/internet/boleta_honorarios/listado_bhe_emitidas.html'
  )
  url.searchParams.set('RUT', rutNorm.split('-')[0])
  url.searchParams.set('DV', rutNorm.split('-')[1])
  url.searchParams.set('PERIODO', `${year}${monthPad}`)
  url.searchParams.set('tipo', 'R') // R = recibidas (receptor = empresa)
  url.searchParams.set('formato', 'XML')

  const res = await fetch(url.toString(), {
    headers: { Cookie: `TOKEN=${token}` },
  })

  if (!res.ok) throw new Error(`SII honorarios error: ${res.status}`)

  const xml = await res.text()
  return parseHonorariosXml(xml)
}

function parseHonorariosXml(xml: string): TaxDocumentInsert[] {
  const parser = new DOMParser()
  const doc = parser.parseFromString(xml, 'text/xml')
  if (!doc) return []

  const docs: TaxDocumentInsert[] = []
  const items = doc.querySelectorAll('BHE, BOLETA')

  for (const item of items) {
    try {
      const folio = parseInt(getText(item, 'NUMBOL,FOLIO') ?? '0')
      if (!folio) continue

      const fechaStr = getText(item, 'FCHEMI,FECHA') ?? ''
      const date = normalizeDate(fechaStr)
      if (!date) continue

      const rutEmisor = getText(item, 'RUTEMP,RUTEMIS') ?? ''
      const nombreEmisor = getText(item, 'RAZSOC,RSCEMP') ?? 'Sin nombre'
      const bruto = parseFloat(getText(item, 'MNTBRUTO,MNTTOTAL') ?? '0')

      // Retención SII: 10.75% del monto bruto
      const retencion = Math.round(bruto * 0.1075)
      const liquido = bruto - retencion

      docs.push({
        company_id: '',
        type: 'BOLETA_HONORARIO',
        folio,
        date,
        rut_counterpart: normalizeRut(rutEmisor),
        name_counterpart: nombreEmisor,
        net_amount: bruto,           // en BHE el bruto ES el neto (sin IVA)
        tax_amount: 0,               // honorarios no tienen IVA
        total_amount: bruto,
        retention_amount: retencion,
        status: 'pending',
        raw_xml: item.outerHTML ?? null,
      })
    } catch (_) {
      // ignorar
    }
  }

  return docs
}

// ── Helpers de parsing ────────────────────────────────────────

function getText(el: Element, tags: string): string | null {
  for (const tag of tags.split(',')) {
    const found = el.querySelector(tag.trim())
    if (found?.textContent) return found.textContent.trim()
  }
  return null
}

function normalizeDate(raw: string): string | null {
  if (!raw) return null
  const clean = raw.replace(/\D/g, '')
  if (clean.length === 8) {
    // YYYYMMDD
    return `${clean.slice(0, 4)}-${clean.slice(4, 6)}-${clean.slice(6, 8)}`
  }
  // Intentar parsear directamente
  const d = new Date(raw)
  if (!isNaN(d.getTime())) {
    return d.toISOString().slice(0, 10)
  }
  return null
}

function daysInMonth(year: number, month: number): number {
  return new Date(year, month, 0).getDate()
}

// ── Handler principal ─────────────────────────────────────────

serve(async (req: Request) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: CORS })
  }

  try {
    const body: FetchRequest = await req.json()
    const { company_id, rut, clave_sii, year, month, type } = body

    if (!company_id || !rut || !clave_sii || !year || !month) {
      return new Response(
        JSON.stringify({ error: 'Faltan parámetros requeridos' }),
        { status: 400, headers: { ...CORS, 'Content-Type': 'application/json' } }
      )
    }

    // Cliente Supabase con service_role para saltarse RLS en inserts masivos
    const supabase = createClient(
      Deno.env.get('SUPABASE_URL')!,
      Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!
    )

    const result: FetchResult = { imported: 0, journalized: 0, skipped: 0, errors: [] }

    // 1. Autenticar en SII
    let token: string
    try {
      token = await authenticate(rut, clave_sii)
    } catch (e) {
      return new Response(
        JSON.stringify({ error: `Error de autenticación SII: ${e.message}` }),
        { status: 401, headers: { ...CORS, 'Content-Type': 'application/json' } }
      )
    }

    // 2. Descargar documentos según tipo solicitado
    let rawDocs: TaxDocumentInsert[] = []

    const fetchTypes = type
      ? [type]
      : ['FACTURA_COMPRA', 'FACTURA_VENTA', 'BOLETA_HONORARIO']

    for (const docType of fetchTypes) {
      try {
        let docs: TaxDocumentInsert[] = []

        if (docType === 'FACTURA_COMPRA') {
          docs = await fetchFacturas(token, rut, year, month, 'compra')
        } else if (docType === 'FACTURA_VENTA') {
          docs = await fetchFacturas(token, rut, year, month, 'venta')
        } else if (docType === 'BOLETA_HONORARIO') {
          docs = await fetchHonorarios(token, rut, year, month)
        }

        rawDocs = [...rawDocs, ...docs.map(d => ({ ...d, company_id }))]
      } catch (e) {
        result.errors.push(`${docType}: ${e.message}`)
      }
    }

    // 3. Insertar documentos (idempotente via ON CONFLICT DO NOTHING)
    for (const doc of rawDocs) {
      const { data: inserted, error } = await supabase
        .from('conta.tax_documents')
        .upsert(doc, {
          onConflict: 'company_id,type,folio',
          ignoreDuplicates: true,
        })
        .select('id, status')
        .single()

      if (error) {
        // Si ignoreDuplicates=true y hay conflicto, inserted=null (ya existía)
        result.skipped++
        continue
      }

      if (inserted) {
        result.imported++

        // 4. Auto-contabilizar si quedó en pending
        if (inserted.status === 'pending') {
          try {
            const { error: journalError } = await supabase.functions.invoke(
              'auto-journalize',
              { body: { tax_document_id: inserted.id, company_id } }
            )
            if (!journalError) result.journalized++
            else result.errors.push(`Asiento doc ${inserted.id}: ${journalError.message}`)
          } catch (e) {
            result.errors.push(`Asiento doc ${inserted.id}: ${e.message}`)
          }
        }
      }
    }

    return new Response(JSON.stringify(result), {
      headers: { ...CORS, 'Content-Type': 'application/json' },
    })
  } catch (e) {
    return new Response(
      JSON.stringify({ error: e.message }),
      { status: 500, headers: { ...CORS, 'Content-Type': 'application/json' } }
    )
  }
})
