-- =============================================================
-- MISTER CONTABILIDAD — Schema SQL Completo
-- Proyecto: mrcontadorchile-cpu (Supabase)
-- Empresa: Mister Contador SpA | RUT: 78.343.698-1
-- Versión: 1.0.0 | Fecha: 2026-03-29
-- =============================================================
-- REGLAS:
--   - Schema separado: conta.*
--   - NUNCA modifica tablas de public.* existentes
--   - RLS en todas las tablas usando get_my_company_id()
--   - Partida doble validada por constraint
--   - Idempotente: se puede ejecutar más de una vez (IF NOT EXISTS)
-- =============================================================

-- =============================================================
-- 0. TABLAS COMPARTIDAS DEL ERP (crear si no existen)
--    Estas son propiedad del ecosistema, no del módulo contabilidad
-- =============================================================

CREATE TABLE IF NOT EXISTS public.module_subscriptions (
  company_id    UUID    NOT NULL REFERENCES public.companies(id) ON DELETE CASCADE,
  module_slug   TEXT    NOT NULL CHECK (module_slug IN ('inventario','contabilidad','rrhh','crm')),
  active        BOOLEAN NOT NULL DEFAULT true,
  activated_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (company_id, module_slug)
);

COMMENT ON TABLE public.module_subscriptions IS 'Registro de módulos activos por empresa del ecosistema Mister ERP';

ALTER TABLE public.module_subscriptions ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE tablename = 'module_subscriptions' AND policyname = 'tenant_isolation'
  ) THEN
    CREATE POLICY tenant_isolation ON public.module_subscriptions
      USING (company_id = get_my_company_id());
  END IF;
END $$;

-- ─────────────────────────────────────────────────────────────

CREATE TABLE IF NOT EXISTS public.erp_events (
  id            UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id    UUID        NOT NULL REFERENCES public.companies(id) ON DELETE CASCADE,
  source_module TEXT        NOT NULL,
  target_module TEXT        NOT NULL,
  event_type    TEXT        NOT NULL CHECK (event_type IN ('venta','compra','liquidacion','devolucion')),
  payload       JSONB       NOT NULL DEFAULT '{}',
  status        TEXT        NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','processed','error')),
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE public.erp_events IS 'Bus de eventos asíncronos entre módulos del ecosistema Mister ERP';
COMMENT ON COLUMN public.erp_events.source_module IS 'Módulo emisor: inventario|contabilidad|rrhh|crm';
COMMENT ON COLUMN public.erp_events.target_module IS 'Módulo receptor: inventario|contabilidad|rrhh|crm';
COMMENT ON COLUMN public.erp_events.payload        IS 'Datos del evento (folio, monto, cuentas, etc.)';

ALTER TABLE public.erp_events ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE tablename = 'erp_events' AND policyname = 'tenant_isolation'
  ) THEN
    CREATE POLICY tenant_isolation ON public.erp_events
      USING (company_id = get_my_company_id());
  END IF;
END $$;

CREATE INDEX IF NOT EXISTS erp_events_company_status_idx
  ON public.erp_events(company_id, status)
  WHERE status = 'pending';

CREATE INDEX IF NOT EXISTS erp_events_target_module_idx
  ON public.erp_events(target_module, status, created_at);


-- =============================================================
-- 1. SCHEMA CONTABILIDAD
-- =============================================================

CREATE SCHEMA IF NOT EXISTS conta;

COMMENT ON SCHEMA conta IS 'Módulo Mister Contabilidad — aislado del schema public';


-- =============================================================
-- 2. conta.cost_centers — Centros de costo
-- =============================================================

CREATE TABLE IF NOT EXISTS conta.cost_centers (
  id          UUID    PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id  UUID    NOT NULL REFERENCES public.companies(id) ON DELETE CASCADE,
  code        TEXT    NOT NULL,
  name        TEXT    NOT NULL,
  active      BOOLEAN NOT NULL DEFAULT true,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (company_id, code)
);

COMMENT ON TABLE conta.cost_centers IS 'Centros de costo para segmentación de ingresos y gastos';

ALTER TABLE conta.cost_centers ENABLE ROW LEVEL SECURITY;

CREATE POLICY tenant_isolation ON conta.cost_centers
  USING (company_id = get_my_company_id());


-- =============================================================
-- 3. conta.accounts — Plan de cuentas
-- =============================================================

CREATE TABLE IF NOT EXISTS conta.accounts (
  id                    UUID    PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id            UUID    NOT NULL REFERENCES public.companies(id) ON DELETE CASCADE,
  code                  TEXT    NOT NULL,
  name                  TEXT    NOT NULL,
  type                  TEXT    NOT NULL CHECK (type IN ('ACTIVO','PASIVO','PATRIMONIO','INGRESO','EGRESO')),
  subtype               TEXT,   -- corriente|no_corriente|operacional|no_operacional|etc
  nature                TEXT    NOT NULL CHECK (nature IN ('DEUDOR','ACREEDOR')),
  level                 INT     NOT NULL CHECK (level BETWEEN 1 AND 4),
  parent_id             UUID    REFERENCES conta.accounts(id) ON DELETE RESTRICT,
  allows_entry          BOOLEAN NOT NULL DEFAULT true,
  cost_center_required  BOOLEAN NOT NULL DEFAULT false,
  active                BOOLEAN NOT NULL DEFAULT true,
  created_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (company_id, code)
);

COMMENT ON TABLE  conta.accounts                   IS 'Plan de cuentas contable — estándar IFRS Pymes Chile';
COMMENT ON COLUMN conta.accounts.code              IS 'Código jerárquico: 1=clase, 1.1=grupo, 1.1.1=cuenta, 1.1.1.1=subcuenta';
COMMENT ON COLUMN conta.accounts.level             IS '1=clase 2=grupo 3=cuenta 4=subcuenta (solo nivel 4 recibe movimientos por defecto)';
COMMENT ON COLUMN conta.accounts.allows_entry      IS 'true solo en subcuentas (nivel 4) que reciben líneas de asiento';
COMMENT ON COLUMN conta.accounts.nature            IS 'DEUDOR aumenta con DEBE; ACREEDOR aumenta con HABER';

ALTER TABLE conta.accounts ENABLE ROW LEVEL SECURITY;

CREATE POLICY tenant_isolation ON conta.accounts
  USING (company_id = get_my_company_id());

CREATE INDEX IF NOT EXISTS accounts_company_code_idx  ON conta.accounts(company_id, code);
CREATE INDEX IF NOT EXISTS accounts_parent_idx        ON conta.accounts(parent_id);
CREATE INDEX IF NOT EXISTS accounts_type_level_idx    ON conta.accounts(company_id, type, level);


-- =============================================================
-- 4. conta.periods — Períodos contables
-- =============================================================

CREATE TABLE IF NOT EXISTS conta.periods (
  id          UUID    PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id  UUID    NOT NULL REFERENCES public.companies(id) ON DELETE CASCADE,
  year        INT     NOT NULL CHECK (year BETWEEN 2000 AND 2099),
  month       INT     NOT NULL CHECK (month BETWEEN 1 AND 12),
  status      TEXT    NOT NULL DEFAULT 'open' CHECK (status IN ('open','closed')),
  closed_at   TIMESTAMPTZ,
  closed_by   UUID    REFERENCES auth.users(id),
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (company_id, year, month)
);

COMMENT ON TABLE conta.periods IS 'Períodos contables mensuales por empresa — impide modificar asientos cerrados';

ALTER TABLE conta.periods ENABLE ROW LEVEL SECURITY;

CREATE POLICY tenant_isolation ON conta.periods
  USING (company_id = get_my_company_id());

CREATE INDEX IF NOT EXISTS periods_company_year_idx ON conta.periods(company_id, year, month);


-- =============================================================
-- 5. conta.journal_entries — Libro diario (asientos)
-- =============================================================

CREATE TABLE IF NOT EXISTS conta.journal_entries (
  id            UUID    PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id    UUID    NOT NULL REFERENCES public.companies(id) ON DELETE CASCADE,
  period_id     UUID    NOT NULL REFERENCES conta.periods(id) ON DELETE RESTRICT,
  number        INT     NOT NULL,
  date          DATE    NOT NULL,
  glosa         TEXT    NOT NULL,
  type          TEXT    NOT NULL DEFAULT 'MANUAL'
                  CHECK (type IN (
                    'MANUAL',
                    'SII_FACTURA',
                    'SII_HONORARIO',
                    'INVENTARIO_VENTA',
                    'INVENTARIO_COMPRA'
                  )),
  source_id     UUID,        -- FK flexible al documento origen (tax_document o erp_event)
  source_module TEXT         CHECK (source_module IN ('contabilidad','inventario','rrhh','crm')),
  status        TEXT    NOT NULL DEFAULT 'draft'
                  CHECK (status IN ('draft','posted','reversed')),
  reversed_by   UUID    REFERENCES conta.journal_entries(id),
  created_by    UUID    NOT NULL REFERENCES auth.users(id),
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (company_id, number)
);

COMMENT ON TABLE  conta.journal_entries            IS 'Libro diario — cada fila es un asiento contable';
COMMENT ON COLUMN conta.journal_entries.number     IS 'Correlativo único por empresa+año, gestionado por función get_next_entry_number()';
COMMENT ON COLUMN conta.journal_entries.source_id  IS 'UUID del documento origen: tax_document.id o erp_event.id';
COMMENT ON COLUMN conta.journal_entries.status     IS 'draft=borrador, posted=contabilizado, reversed=revertido';

ALTER TABLE conta.journal_entries ENABLE ROW LEVEL SECURITY;

CREATE POLICY tenant_isolation ON conta.journal_entries
  USING (company_id = get_my_company_id());

CREATE INDEX IF NOT EXISTS je_company_period_idx  ON conta.journal_entries(company_id, period_id);
CREATE INDEX IF NOT EXISTS je_company_date_idx    ON conta.journal_entries(company_id, date DESC);
CREATE INDEX IF NOT EXISTS je_source_idx          ON conta.journal_entries(source_module, source_id)
  WHERE source_id IS NOT NULL;


-- =============================================================
-- 6. conta.journal_lines — Líneas de asiento (partida doble)
-- =============================================================

CREATE TABLE IF NOT EXISTS conta.journal_lines (
  id              UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
  entry_id        UUID         NOT NULL REFERENCES conta.journal_entries(id) ON DELETE CASCADE,
  account_id      UUID         NOT NULL REFERENCES conta.accounts(id) ON DELETE RESTRICT,
  cost_center_id  UUID         REFERENCES conta.cost_centers(id) ON DELETE RESTRICT,
  debit           NUMERIC(14,2) NOT NULL DEFAULT 0 CHECK (debit >= 0),
  credit          NUMERIC(14,2) NOT NULL DEFAULT 0 CHECK (credit >= 0),
  description     TEXT,
  created_at      TIMESTAMPTZ  NOT NULL DEFAULT now(),
  -- Partida doble: una línea solo puede ser DEBE o HABER, nunca ambos
  CONSTRAINT debit_xor_credit CHECK (
    (debit > 0 AND credit = 0) OR (debit = 0 AND credit > 0)
  )
);

COMMENT ON TABLE  conta.journal_lines                   IS 'Líneas de asiento — implementa la partida doble';
COMMENT ON COLUMN conta.journal_lines.debit             IS 'Monto DEBE (cargo). Debe ser 0 si credit > 0';
COMMENT ON COLUMN conta.journal_lines.credit            IS 'Monto HABER (abono). Debe ser 0 si debit > 0';
COMMENT ON COLUMN conta.journal_lines.cost_center_id    IS 'Opcional, requerido si account.cost_center_required = true';

ALTER TABLE conta.journal_lines ENABLE ROW LEVEL SECURITY;

-- RLS via join a journal_entries (que ya filtra por company_id)
CREATE POLICY tenant_isolation ON conta.journal_lines
  USING (
    entry_id IN (
      SELECT id FROM conta.journal_entries
      WHERE company_id = get_my_company_id()
    )
  );

CREATE INDEX IF NOT EXISTS jl_entry_idx    ON conta.journal_lines(entry_id);
CREATE INDEX IF NOT EXISTS jl_account_idx  ON conta.journal_lines(account_id);


-- =============================================================
-- 7. conta.tax_documents — Documentos SII
-- =============================================================

CREATE TABLE IF NOT EXISTS conta.tax_documents (
  id                  UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id          UUID         NOT NULL REFERENCES public.companies(id) ON DELETE CASCADE,
  type                TEXT         NOT NULL
                        CHECK (type IN (
                          'FACTURA_COMPRA',
                          'FACTURA_VENTA',
                          'BOLETA_HONORARIO',
                          'NOTA_CREDITO',
                          'NOTA_DEBITO'
                        )),
  folio               INT          NOT NULL,
  date                DATE         NOT NULL,
  rut_counterpart     TEXT         NOT NULL,
  name_counterpart    TEXT         NOT NULL,
  net_amount          NUMERIC(14,2) NOT NULL DEFAULT 0,
  tax_amount          NUMERIC(14,2) NOT NULL DEFAULT 0,   -- IVA 19%
  total_amount        NUMERIC(14,2) NOT NULL DEFAULT 0,
  retention_amount    NUMERIC(14,2) NOT NULL DEFAULT 0,   -- Retención 10.75% honorarios
  status              TEXT         NOT NULL DEFAULT 'pending'
                        CHECK (status IN ('pending','journalized','rejected')),
  journal_entry_id    UUID         REFERENCES conta.journal_entries(id) ON DELETE SET NULL,
  raw_xml             TEXT,
  created_at          TIMESTAMPTZ  NOT NULL DEFAULT now(),
  -- Idempotencia: misma empresa + tipo + folio = mismo documento
  UNIQUE (company_id, type, folio)
);

COMMENT ON TABLE  conta.tax_documents                    IS 'Documentos tributarios importados desde el SII';
COMMENT ON COLUMN conta.tax_documents.retention_amount   IS 'Solo para BOLETA_HONORARIO: 10.75% del monto bruto';
COMMENT ON COLUMN conta.tax_documents.status             IS 'pending=importado sin asiento, journalized=contabilizado, rejected=rechazado';
COMMENT ON COLUMN conta.tax_documents.raw_xml            IS 'XML original descargado del SII para auditoría';

ALTER TABLE conta.tax_documents ENABLE ROW LEVEL SECURITY;

CREATE POLICY tenant_isolation ON conta.tax_documents
  USING (company_id = get_my_company_id());

CREATE INDEX IF NOT EXISTS td_company_status_idx  ON conta.tax_documents(company_id, status);
CREATE INDEX IF NOT EXISTS td_company_date_idx    ON conta.tax_documents(company_id, date DESC);
CREATE INDEX IF NOT EXISTS td_company_type_idx    ON conta.tax_documents(company_id, type, date DESC);


-- =============================================================
-- 8. FUNCIONES AUXILIARES
-- =============================================================

-- 8.1 Correlativo de asiento por empresa+año
CREATE OR REPLACE FUNCTION conta.get_next_entry_number(p_company_id UUID, p_year INT)
RETURNS INT
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_next INT;
BEGIN
  SELECT COALESCE(MAX(je.number), 0) + 1
    INTO v_next
    FROM conta.journal_entries je
    JOIN conta.periods p ON p.id = je.period_id
   WHERE je.company_id = p_company_id
     AND p.year = p_year;
  RETURN v_next;
END;
$$;

COMMENT ON FUNCTION conta.get_next_entry_number IS
  'Retorna el siguiente número correlativo de asiento para empresa+año. Llamar dentro de transacción para evitar gaps.';

-- ─────────────────────────────────────────────────────────────

-- 8.2 Validar que un asiento cuadre (SUM debit = SUM credit)
CREATE OR REPLACE FUNCTION conta.validate_entry_balance(p_entry_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_debit  NUMERIC;
  v_credit NUMERIC;
BEGIN
  SELECT
    COALESCE(SUM(debit),  0),
    COALESCE(SUM(credit), 0)
  INTO v_debit, v_credit
  FROM conta.journal_lines
  WHERE entry_id = p_entry_id;

  RETURN v_debit = v_credit AND v_debit > 0;
END;
$$;

COMMENT ON FUNCTION conta.validate_entry_balance IS
  'Verifica partida doble: retorna TRUE si SUM(debit)=SUM(credit)>0.';

-- ─────────────────────────────────────────────────────────────

-- 8.3 Trigger: impedir modificar líneas de asientos en período cerrado
CREATE OR REPLACE FUNCTION conta.prevent_closed_period_modification()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
  v_period_status TEXT;
BEGIN
  SELECT p.status
    INTO v_period_status
    FROM conta.journal_entries je
    JOIN conta.periods p ON p.id = je.period_id
   WHERE je.id = COALESCE(NEW.entry_id, OLD.entry_id);

  IF v_period_status = 'closed' THEN
    RAISE EXCEPTION 'No se puede modificar asientos de un período cerrado.';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_prevent_closed_period ON conta.journal_lines;
CREATE TRIGGER trg_prevent_closed_period
  BEFORE INSERT OR UPDATE OR DELETE ON conta.journal_lines
  FOR EACH ROW EXECUTE FUNCTION conta.prevent_closed_period_modification();

-- ─────────────────────────────────────────────────────────────

-- 8.4 Trigger: updated_at automático en journal_entries
CREATE OR REPLACE FUNCTION conta.set_updated_at()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_je_updated_at ON conta.journal_entries;
CREATE TRIGGER trg_je_updated_at
  BEFORE UPDATE ON conta.journal_entries
  FOR EACH ROW EXECUTE FUNCTION conta.set_updated_at();

-- ─────────────────────────────────────────────────────────────

-- 8.5 Función: obtener saldos de cuentas para un período (usada en reportes)
CREATE OR REPLACE FUNCTION conta.get_account_balances(
  p_company_id  UUID,
  p_year        INT,
  p_month_from  INT DEFAULT 1,
  p_month_to    INT DEFAULT 12
)
RETURNS TABLE (
  account_id    UUID,
  code          TEXT,
  name          TEXT,
  type          TEXT,
  nature        TEXT,
  total_debit   NUMERIC,
  total_credit  NUMERIC,
  balance       NUMERIC   -- positivo=saldo deudor, negativo=saldo acreedor
)
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
  RETURN QUERY
  SELECT
    a.id                          AS account_id,
    a.code,
    a.name,
    a.type,
    a.nature,
    COALESCE(SUM(jl.debit),  0)  AS total_debit,
    COALESCE(SUM(jl.credit), 0)  AS total_credit,
    COALESCE(SUM(jl.debit),  0)
      - COALESCE(SUM(jl.credit), 0) AS balance
  FROM conta.accounts a
  LEFT JOIN conta.journal_lines  jl ON jl.account_id = a.id
  LEFT JOIN conta.journal_entries je ON je.id = jl.entry_id
                                    AND je.company_id = p_company_id
                                    AND je.status = 'posted'
  LEFT JOIN conta.periods p  ON p.id = je.period_id
                             AND p.year = p_year
                             AND p.month BETWEEN p_month_from AND p_month_to
  WHERE a.company_id = p_company_id
    AND a.allows_entry = true
  GROUP BY a.id, a.code, a.name, a.type, a.nature
  ORDER BY a.code;
END;
$$;


-- =============================================================
-- 9. PLAN DE CUENTAS BASE CHILENO — IFRS PYMES
--    Se inserta para CADA empresa al activar el módulo.
--    Esta función recibe p_company_id y crea el plan completo.
-- =============================================================

CREATE OR REPLACE FUNCTION conta.seed_chart_of_accounts(p_company_id UUID)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  -- UUIDs para cuentas padre (necesarios para FK parent_id)
  -- Clase 1 — Activos
  id_1        UUID; id_1_1      UUID; id_1_2      UUID;
  id_1_1_1    UUID; id_1_1_2    UUID; id_1_1_3    UUID;
  id_1_1_4    UUID; id_1_1_5    UUID; id_1_1_6    UUID;
  id_1_1_7    UUID; id_1_1_8    UUID;
  id_1_2_1    UUID; id_1_2_2    UUID; id_1_2_3    UUID;
  -- Clase 2 — Pasivos
  id_2        UUID; id_2_1      UUID; id_2_2      UUID;
  id_2_1_1    UUID; id_2_1_2    UUID; id_2_1_3    UUID;
  id_2_1_4    UUID; id_2_1_5    UUID; id_2_1_6    UUID;
  id_2_1_7    UUID; id_2_1_8    UUID;
  id_2_2_1    UUID;
  -- Clase 3 — Patrimonio
  id_3        UUID; id_3_1      UUID;
  -- Clase 4 — Ingresos
  id_4        UUID; id_4_1      UUID; id_4_2      UUID;
  -- Clase 5 — Costo de Ventas
  id_5        UUID; id_5_1      UUID;
  -- Clase 6 — Gastos Operacionales
  id_6        UUID; id_6_1      UUID;
  -- Clase 7 — Gastos/Ingresos No Operacionales
  id_7        UUID; id_7_1      UUID;

BEGIN
  -- ── CLASE 1 — ACTIVOS ──────────────────────────────────────
  id_1 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_1, p_company_id, '1', 'ACTIVOS', 'ACTIVO', NULL, 'DEUDOR', 1, NULL, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  -- Grupo 1.1 — Activo Corriente
  id_1_1 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_1_1, p_company_id, '1.1', 'Activo Corriente', 'ACTIVO', 'corriente', 'DEUDOR', 2, id_1, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  -- Cuentas nivel 3 bajo 1.1
  id_1_1_1 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_1_1_1, p_company_id, '1.1.1', 'Disponible', 'ACTIVO', 'corriente', 'DEUDOR', 3, id_1_1, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  id_1_1_2 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_1_1_2, p_company_id, '1.1.2', 'Depósitos a Plazo', 'ACTIVO', 'corriente', 'DEUDOR', 3, id_1_1, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  id_1_1_3 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_1_1_3, p_company_id, '1.1.3', 'Cuentas por Cobrar Clientes', 'ACTIVO', 'corriente', 'DEUDOR', 3, id_1_1, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  id_1_1_4 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_1_1_4, p_company_id, '1.1.4', 'Documentos por Cobrar', 'ACTIVO', 'corriente', 'DEUDOR', 3, id_1_1, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  id_1_1_5 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_1_1_5, p_company_id, '1.1.5', 'Deudores Varios', 'ACTIVO', 'corriente', 'DEUDOR', 3, id_1_1, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  id_1_1_6 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_1_1_6, p_company_id, '1.1.6', 'IVA Crédito Fiscal', 'ACTIVO', 'corriente', 'DEUDOR', 3, id_1_1, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  id_1_1_7 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_1_1_7, p_company_id, '1.1.7', 'Otros Activos Corrientes', 'ACTIVO', 'corriente', 'DEUDOR', 3, id_1_1, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  id_1_1_8 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_1_1_8, p_company_id, '1.1.8', 'Existencias', 'ACTIVO', 'corriente', 'DEUDOR', 3, id_1_1, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  -- Subcuentas nivel 4 de Disponible (1.1.1)
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES
    (gen_random_uuid(), p_company_id, '1.1.1.1', 'Caja', 'ACTIVO', 'corriente', 'DEUDOR', 4, id_1_1_1, true),
    (gen_random_uuid(), p_company_id, '1.1.1.2', 'Banco Estado Cta Cte', 'ACTIVO', 'corriente', 'DEUDOR', 4, id_1_1_1, true),
    (gen_random_uuid(), p_company_id, '1.1.1.3', 'Banco BCI Cta Cte', 'ACTIVO', 'corriente', 'DEUDOR', 4, id_1_1_1, true),
    (gen_random_uuid(), p_company_id, '1.1.1.4', 'Banco Santander Cta Cte', 'ACTIVO', 'corriente', 'DEUDOR', 4, id_1_1_1, true),
    (gen_random_uuid(), p_company_id, '1.1.1.5', 'Banco Scotiabank Cta Cte', 'ACTIVO', 'corriente', 'DEUDOR', 4, id_1_1_1, true),
    (gen_random_uuid(), p_company_id, '1.1.1.9', 'Otros Bancos', 'ACTIVO', 'corriente', 'DEUDOR', 4, id_1_1_1, true)
  ON CONFLICT (company_id, code) DO NOTHING;

  -- Subcuentas nivel 4 de Depósitos a Plazo (1.1.2)
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES
    (gen_random_uuid(), p_company_id, '1.1.2.1', 'Depósitos a Plazo', 'ACTIVO', 'corriente', 'DEUDOR', 4, id_1_1_2, true)
  ON CONFLICT (company_id, code) DO NOTHING;

  -- Subcuentas nivel 4 de Clientes (1.1.3)
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES
    (gen_random_uuid(), p_company_id, '1.1.3.1', 'Clientes Nacionales', 'ACTIVO', 'corriente', 'DEUDOR', 4, id_1_1_3, true),
    (gen_random_uuid(), p_company_id, '1.1.3.2', 'Clientes Extranjeros', 'ACTIVO', 'corriente', 'DEUDOR', 4, id_1_1_3, true)
  ON CONFLICT (company_id, code) DO NOTHING;

  -- Subcuentas nivel 4 de Documentos por Cobrar (1.1.4)
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES
    (gen_random_uuid(), p_company_id, '1.1.4.1', 'Letras por Cobrar', 'ACTIVO', 'corriente', 'DEUDOR', 4, id_1_1_4, true),
    (gen_random_uuid(), p_company_id, '1.1.4.2', 'Cheques por Cobrar', 'ACTIVO', 'corriente', 'DEUDOR', 4, id_1_1_4, true)
  ON CONFLICT (company_id, code) DO NOTHING;

  -- Subcuentas nivel 4 de Deudores Varios (1.1.5)
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES
    (gen_random_uuid(), p_company_id, '1.1.5.1', 'Deudores Varios', 'ACTIVO', 'corriente', 'DEUDOR', 4, id_1_1_5, true)
  ON CONFLICT (company_id, code) DO NOTHING;

  -- Subcuentas nivel 4 de IVA Crédito Fiscal (1.1.6)
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES
    (gen_random_uuid(), p_company_id, '1.1.6.1', 'IVA Crédito Fiscal', 'ACTIVO', 'corriente', 'DEUDOR', 4, id_1_1_6, true)
  ON CONFLICT (company_id, code) DO NOTHING;

  -- Subcuentas nivel 4 de Otros Activos Corrientes (1.1.7)
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES
    (gen_random_uuid(), p_company_id, '1.1.7.1', 'PPM Acumulado', 'ACTIVO', 'corriente', 'DEUDOR', 4, id_1_1_7, true),
    (gen_random_uuid(), p_company_id, '1.1.7.2', 'Anticipo a Proveedores', 'ACTIVO', 'corriente', 'DEUDOR', 4, id_1_1_7, true),
    (gen_random_uuid(), p_company_id, '1.1.7.3', 'Gastos Pagados por Anticipado', 'ACTIVO', 'corriente', 'DEUDOR', 4, id_1_1_7, true)
  ON CONFLICT (company_id, code) DO NOTHING;

  -- Subcuentas nivel 4 de Existencias (1.1.8)
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES
    (gen_random_uuid(), p_company_id, '1.1.8.1', 'Mercaderías', 'ACTIVO', 'corriente', 'DEUDOR', 4, id_1_1_8, true),
    (gen_random_uuid(), p_company_id, '1.1.8.2', 'Materias Primas', 'ACTIVO', 'corriente', 'DEUDOR', 4, id_1_1_8, true),
    (gen_random_uuid(), p_company_id, '1.1.8.3', 'Productos Terminados', 'ACTIVO', 'corriente', 'DEUDOR', 4, id_1_1_8, true)
  ON CONFLICT (company_id, code) DO NOTHING;

  -- Grupo 1.2 — Activo No Corriente
  id_1_2 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_1_2, p_company_id, '1.2', 'Activo No Corriente', 'ACTIVO', 'no_corriente', 'DEUDOR', 2, id_1, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  id_1_2_1 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_1_2_1, p_company_id, '1.2.1', 'Activo Fijo', 'ACTIVO', 'no_corriente', 'DEUDOR', 3, id_1_2, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  id_1_2_2 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_1_2_2, p_company_id, '1.2.2', 'Depreciación Acumulada', 'ACTIVO', 'no_corriente', 'ACREEDOR', 3, id_1_2, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  id_1_2_3 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_1_2_3, p_company_id, '1.2.3', 'Intangibles', 'ACTIVO', 'no_corriente', 'DEUDOR', 3, id_1_2, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  -- Subcuentas nivel 4 de Activo Fijo (1.2.1)
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES
    (gen_random_uuid(), p_company_id, '1.2.1.1', 'Terrenos', 'ACTIVO', 'no_corriente', 'DEUDOR', 4, id_1_2_1, true),
    (gen_random_uuid(), p_company_id, '1.2.1.2', 'Construcciones e Instalaciones', 'ACTIVO', 'no_corriente', 'DEUDOR', 4, id_1_2_1, true),
    (gen_random_uuid(), p_company_id, '1.2.1.3', 'Maquinaria y Equipos', 'ACTIVO', 'no_corriente', 'DEUDOR', 4, id_1_2_1, true),
    (gen_random_uuid(), p_company_id, '1.2.1.4', 'Muebles y Útiles', 'ACTIVO', 'no_corriente', 'DEUDOR', 4, id_1_2_1, true),
    (gen_random_uuid(), p_company_id, '1.2.1.5', 'Vehículos', 'ACTIVO', 'no_corriente', 'DEUDOR', 4, id_1_2_1, true),
    (gen_random_uuid(), p_company_id, '1.2.1.6', 'Equipos Computacionales', 'ACTIVO', 'no_corriente', 'DEUDOR', 4, id_1_2_1, true)
  ON CONFLICT (company_id, code) DO NOTHING;

  -- Subcuentas nivel 4 de Depreciación Acumulada (1.2.2)
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES
    (gen_random_uuid(), p_company_id, '1.2.2.1', 'Dep. Acum. Construcciones', 'ACTIVO', 'no_corriente', 'ACREEDOR', 4, id_1_2_2, true),
    (gen_random_uuid(), p_company_id, '1.2.2.2', 'Dep. Acum. Maquinaria y Equipos', 'ACTIVO', 'no_corriente', 'ACREEDOR', 4, id_1_2_2, true),
    (gen_random_uuid(), p_company_id, '1.2.2.3', 'Dep. Acum. Muebles y Útiles', 'ACTIVO', 'no_corriente', 'ACREEDOR', 4, id_1_2_2, true),
    (gen_random_uuid(), p_company_id, '1.2.2.4', 'Dep. Acum. Vehículos', 'ACTIVO', 'no_corriente', 'ACREEDOR', 4, id_1_2_2, true),
    (gen_random_uuid(), p_company_id, '1.2.2.5', 'Dep. Acum. Equipos Computacionales', 'ACTIVO', 'no_corriente', 'ACREEDOR', 4, id_1_2_2, true)
  ON CONFLICT (company_id, code) DO NOTHING;

  -- Subcuentas nivel 4 de Intangibles (1.2.3)
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES
    (gen_random_uuid(), p_company_id, '1.2.3.1', 'Marcas y Patentes', 'ACTIVO', 'no_corriente', 'DEUDOR', 4, id_1_2_3, true),
    (gen_random_uuid(), p_company_id, '1.2.3.2', 'Software', 'ACTIVO', 'no_corriente', 'DEUDOR', 4, id_1_2_3, true)
  ON CONFLICT (company_id, code) DO NOTHING;


  -- ── CLASE 2 — PASIVOS ──────────────────────────────────────
  id_2 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_2, p_company_id, '2', 'PASIVOS', 'PASIVO', NULL, 'ACREEDOR', 1, NULL, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  -- Grupo 2.1 — Pasivo Corriente
  id_2_1 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_2_1, p_company_id, '2.1', 'Pasivo Corriente', 'PASIVO', 'corriente', 'ACREEDOR', 2, id_2, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  id_2_1_1 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_2_1_1, p_company_id, '2.1.1', 'Proveedores', 'PASIVO', 'corriente', 'ACREEDOR', 3, id_2_1, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  id_2_1_2 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_2_1_2, p_company_id, '2.1.2', 'Documentos por Pagar', 'PASIVO', 'corriente', 'ACREEDOR', 3, id_2_1, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  id_2_1_3 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_2_1_3, p_company_id, '2.1.3', 'IVA Débito Fiscal', 'PASIVO', 'corriente', 'ACREEDOR', 3, id_2_1, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  id_2_1_4 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_2_1_4, p_company_id, '2.1.4', 'PPM por Pagar', 'PASIVO', 'corriente', 'ACREEDOR', 3, id_2_1, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  id_2_1_5 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_2_1_5, p_company_id, '2.1.5', 'Honorarios por Pagar', 'PASIVO', 'corriente', 'ACREEDOR', 3, id_2_1, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  id_2_1_6 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_2_1_6, p_company_id, '2.1.6', 'Retención Honorarios por Pagar', 'PASIVO', 'corriente', 'ACREEDOR', 3, id_2_1, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  id_2_1_7 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_2_1_7, p_company_id, '2.1.7', 'Sueldos por Pagar', 'PASIVO', 'corriente', 'ACREEDOR', 3, id_2_1, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  id_2_1_8 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_2_1_8, p_company_id, '2.1.8', 'Leyes Sociales por Pagar', 'PASIVO', 'corriente', 'ACREEDOR', 3, id_2_1, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  -- Subcuentas nivel 4 de Proveedores (2.1.1)
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES
    (gen_random_uuid(), p_company_id, '2.1.1.1', 'Proveedores Nacionales', 'PASIVO', 'corriente', 'ACREEDOR', 4, id_2_1_1, true),
    (gen_random_uuid(), p_company_id, '2.1.1.2', 'Proveedores Extranjeros', 'PASIVO', 'corriente', 'ACREEDOR', 4, id_2_1_1, true)
  ON CONFLICT (company_id, code) DO NOTHING;

  -- Subcuentas nivel 4 de Documentos por Pagar (2.1.2)
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES
    (gen_random_uuid(), p_company_id, '2.1.2.1', 'Letras por Pagar', 'PASIVO', 'corriente', 'ACREEDOR', 4, id_2_1_2, true),
    (gen_random_uuid(), p_company_id, '2.1.2.2', 'Pagarés por Pagar', 'PASIVO', 'corriente', 'ACREEDOR', 4, id_2_1_2, true)
  ON CONFLICT (company_id, code) DO NOTHING;

  -- Subcuentas nivel 4 de IVA Débito Fiscal (2.1.3)
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES
    (gen_random_uuid(), p_company_id, '2.1.3.1', 'IVA Débito Fiscal', 'PASIVO', 'corriente', 'ACREEDOR', 4, id_2_1_3, true)
  ON CONFLICT (company_id, code) DO NOTHING;

  -- Subcuentas nivel 4 de PPM por Pagar (2.1.4)
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES
    (gen_random_uuid(), p_company_id, '2.1.4.1', 'PPM por Pagar', 'PASIVO', 'corriente', 'ACREEDOR', 4, id_2_1_4, true)
  ON CONFLICT (company_id, code) DO NOTHING;

  -- Subcuentas nivel 4 de Honorarios por Pagar (2.1.5)
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES
    (gen_random_uuid(), p_company_id, '2.1.5.1', 'Honorarios por Pagar', 'PASIVO', 'corriente', 'ACREEDOR', 4, id_2_1_5, true)
  ON CONFLICT (company_id, code) DO NOTHING;

  -- Subcuentas nivel 4 de Retención Honorarios (2.1.6)
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES
    (gen_random_uuid(), p_company_id, '2.1.6.1', 'Retención Honorarios por Pagar', 'PASIVO', 'corriente', 'ACREEDOR', 4, id_2_1_6, true)
  ON CONFLICT (company_id, code) DO NOTHING;

  -- Subcuentas nivel 4 de Sueldos por Pagar (2.1.7)
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES
    (gen_random_uuid(), p_company_id, '2.1.7.1', 'Sueldos por Pagar', 'PASIVO', 'corriente', 'ACREEDOR', 4, id_2_1_7, true),
    (gen_random_uuid(), p_company_id, '2.1.7.2', 'Gratificaciones por Pagar', 'PASIVO', 'corriente', 'ACREEDOR', 4, id_2_1_7, true)
  ON CONFLICT (company_id, code) DO NOTHING;

  -- Subcuentas nivel 4 de Leyes Sociales (2.1.8)
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES
    (gen_random_uuid(), p_company_id, '2.1.8.1', 'AFP por Pagar', 'PASIVO', 'corriente', 'ACREEDOR', 4, id_2_1_8, true),
    (gen_random_uuid(), p_company_id, '2.1.8.2', 'Isapre/Fonasa por Pagar', 'PASIVO', 'corriente', 'ACREEDOR', 4, id_2_1_8, true),
    (gen_random_uuid(), p_company_id, '2.1.8.3', 'Seguro Cesantía por Pagar', 'PASIVO', 'corriente', 'ACREEDOR', 4, id_2_1_8, true),
    (gen_random_uuid(), p_company_id, '2.1.8.4', 'Mutual de Seguridad por Pagar', 'PASIVO', 'corriente', 'ACREEDOR', 4, id_2_1_8, true)
  ON CONFLICT (company_id, code) DO NOTHING;

  -- Grupo 2.2 — Pasivo No Corriente
  id_2_2 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_2_2, p_company_id, '2.2', 'Pasivo No Corriente', 'PASIVO', 'no_corriente', 'ACREEDOR', 2, id_2, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  id_2_2_1 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_2_2_1, p_company_id, '2.2.1', 'Préstamos Bancarios LP', 'PASIVO', 'no_corriente', 'ACREEDOR', 3, id_2_2, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES
    (gen_random_uuid(), p_company_id, '2.2.1.1', 'Préstamos Bancarios Largo Plazo', 'PASIVO', 'no_corriente', 'ACREEDOR', 4, id_2_2_1, true),
    (gen_random_uuid(), p_company_id, '2.2.1.2', 'Leasing Financiero LP', 'PASIVO', 'no_corriente', 'ACREEDOR', 4, id_2_2_1, true)
  ON CONFLICT (company_id, code) DO NOTHING;


  -- ── CLASE 3 — PATRIMONIO ───────────────────────────────────
  id_3 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_3, p_company_id, '3', 'PATRIMONIO', 'PATRIMONIO', NULL, 'ACREEDOR', 1, NULL, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  id_3_1 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_3_1, p_company_id, '3.1', 'Patrimonio Neto', 'PATRIMONIO', NULL, 'ACREEDOR', 2, id_3, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES
    (gen_random_uuid(), p_company_id, '3.1.1', 'Capital', 'PATRIMONIO', NULL, 'ACREEDOR', 3, id_3_1, false),
    (gen_random_uuid(), p_company_id, '3.1.2', 'Reservas', 'PATRIMONIO', NULL, 'ACREEDOR', 3, id_3_1, false),
    (gen_random_uuid(), p_company_id, '3.1.3', 'Resultado del Ejercicio Anterior', 'PATRIMONIO', NULL, 'ACREEDOR', 3, id_3_1, false),
    (gen_random_uuid(), p_company_id, '3.1.4', 'Resultado del Ejercicio', 'PATRIMONIO', NULL, 'ACREEDOR', 3, id_3_1, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  -- Subcuentas nivel 4 de Patrimonio
  DECLARE
    id_3_1_1 UUID; id_3_1_2 UUID; id_3_1_3 UUID; id_3_1_4 UUID;
  BEGIN
    SELECT id INTO id_3_1_1 FROM conta.accounts WHERE company_id = p_company_id AND code = '3.1.1';
    SELECT id INTO id_3_1_2 FROM conta.accounts WHERE company_id = p_company_id AND code = '3.1.2';
    SELECT id INTO id_3_1_3 FROM conta.accounts WHERE company_id = p_company_id AND code = '3.1.3';
    SELECT id INTO id_3_1_4 FROM conta.accounts WHERE company_id = p_company_id AND code = '3.1.4';

    INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
    VALUES
      (gen_random_uuid(), p_company_id, '3.1.1.1', 'Capital Pagado', 'PATRIMONIO', NULL, 'ACREEDOR', 4, id_3_1_1, true),
      (gen_random_uuid(), p_company_id, '3.1.2.1', 'Reserva Legal', 'PATRIMONIO', NULL, 'ACREEDOR', 4, id_3_1_2, true),
      (gen_random_uuid(), p_company_id, '3.1.2.2', 'Otras Reservas', 'PATRIMONIO', NULL, 'ACREEDOR', 4, id_3_1_2, true),
      (gen_random_uuid(), p_company_id, '3.1.3.1', 'Resultado del Ejercicio Anterior', 'PATRIMONIO', NULL, 'ACREEDOR', 4, id_3_1_3, true),
      (gen_random_uuid(), p_company_id, '3.1.4.1', 'Resultado del Ejercicio', 'PATRIMONIO', NULL, 'ACREEDOR', 4, id_3_1_4, true)
    ON CONFLICT (company_id, code) DO NOTHING;
  END;


  -- ── CLASE 4 — INGRESOS ─────────────────────────────────────
  id_4 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_4, p_company_id, '4', 'INGRESOS', 'INGRESO', NULL, 'ACREEDOR', 1, NULL, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  id_4_1 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_4_1, p_company_id, '4.1', 'Ingresos Operacionales', 'INGRESO', 'operacional', 'ACREEDOR', 2, id_4, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  id_4_2 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_4_2, p_company_id, '4.2', 'Ingresos No Operacionales', 'INGRESO', 'no_operacional', 'ACREEDOR', 2, id_4, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES
    (gen_random_uuid(), p_company_id, '4.1.1', 'Ventas', 'INGRESO', 'operacional', 'ACREEDOR', 3, id_4_1, false),
    (gen_random_uuid(), p_company_id, '4.1.2', 'Ingresos por Servicios', 'INGRESO', 'operacional', 'ACREEDOR', 3, id_4_1, false),
    (gen_random_uuid(), p_company_id, '4.1.3', 'Otros Ingresos Operacionales', 'INGRESO', 'operacional', 'ACREEDOR', 3, id_4_1, false),
    (gen_random_uuid(), p_company_id, '4.2.1', 'Ingresos No Operacionales', 'INGRESO', 'no_operacional', 'ACREEDOR', 3, id_4_2, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  -- Subcuentas nivel 4 de Ingresos
  DECLARE
    id_4_1_1 UUID; id_4_1_2 UUID; id_4_1_3 UUID; id_4_2_1 UUID;
  BEGIN
    SELECT id INTO id_4_1_1 FROM conta.accounts WHERE company_id = p_company_id AND code = '4.1.1';
    SELECT id INTO id_4_1_2 FROM conta.accounts WHERE company_id = p_company_id AND code = '4.1.2';
    SELECT id INTO id_4_1_3 FROM conta.accounts WHERE company_id = p_company_id AND code = '4.1.3';
    SELECT id INTO id_4_2_1 FROM conta.accounts WHERE company_id = p_company_id AND code = '4.2.1';

    INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
    VALUES
      (gen_random_uuid(), p_company_id, '4.1.1.1', 'Ventas Mercaderías', 'INGRESO', 'operacional', 'ACREEDOR', 4, id_4_1_1, true),
      (gen_random_uuid(), p_company_id, '4.1.1.2', 'Ventas Productos', 'INGRESO', 'operacional', 'ACREEDOR', 4, id_4_1_1, true),
      (gen_random_uuid(), p_company_id, '4.1.2.1', 'Ingresos por Servicios', 'INGRESO', 'operacional', 'ACREEDOR', 4, id_4_1_2, true),
      (gen_random_uuid(), p_company_id, '4.1.3.1', 'Otros Ingresos Operacionales', 'INGRESO', 'operacional', 'ACREEDOR', 4, id_4_1_3, true),
      (gen_random_uuid(), p_company_id, '4.2.1.1', 'Intereses Ganados', 'INGRESO', 'no_operacional', 'ACREEDOR', 4, id_4_2_1, true),
      (gen_random_uuid(), p_company_id, '4.2.1.2', 'Utilidad en Venta de Activos', 'INGRESO', 'no_operacional', 'ACREEDOR', 4, id_4_2_1, true),
      (gen_random_uuid(), p_company_id, '4.2.1.3', 'Otros Ingresos No Operacionales', 'INGRESO', 'no_operacional', 'ACREEDOR', 4, id_4_2_1, true)
    ON CONFLICT (company_id, code) DO NOTHING;
  END;


  -- ── CLASE 5 — COSTO DE VENTAS ──────────────────────────────
  id_5 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_5, p_company_id, '5', 'COSTO DE VENTAS', 'EGRESO', NULL, 'DEUDOR', 1, NULL, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  id_5_1 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_5_1, p_company_id, '5.1', 'Costo de Ventas', 'EGRESO', 'operacional', 'DEUDOR', 2, id_5, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES
    (gen_random_uuid(), p_company_id, '5.1.1', 'Costo de Ventas', 'EGRESO', 'operacional', 'DEUDOR', 3, id_5_1, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  DECLARE id_5_1_1 UUID; BEGIN
    SELECT id INTO id_5_1_1 FROM conta.accounts WHERE company_id = p_company_id AND code = '5.1.1';
    INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
    VALUES
      (gen_random_uuid(), p_company_id, '5.1.1.1', 'Costo de Ventas Mercaderías', 'EGRESO', 'operacional', 'DEUDOR', 4, id_5_1_1, true),
      (gen_random_uuid(), p_company_id, '5.1.1.2', 'Costo de Ventas Servicios', 'EGRESO', 'operacional', 'DEUDOR', 4, id_5_1_1, true)
    ON CONFLICT (company_id, code) DO NOTHING;
  END;


  -- ── CLASE 6 — GASTOS OPERACIONALES ────────────────────────
  id_6 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_6, p_company_id, '6', 'GASTOS OPERACIONALES', 'EGRESO', NULL, 'DEUDOR', 1, NULL, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  id_6_1 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_6_1, p_company_id, '6.1', 'Gastos Operacionales', 'EGRESO', 'operacional', 'DEUDOR', 2, id_6, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES
    (gen_random_uuid(), p_company_id, '6.1.1', 'Remuneraciones', 'EGRESO', 'operacional', 'DEUDOR', 3, id_6_1, false),
    (gen_random_uuid(), p_company_id, '6.1.2', 'Honorarios', 'EGRESO', 'operacional', 'DEUDOR', 3, id_6_1, false),
    (gen_random_uuid(), p_company_id, '6.1.3', 'Arriendo', 'EGRESO', 'operacional', 'DEUDOR', 3, id_6_1, false),
    (gen_random_uuid(), p_company_id, '6.1.4', 'Servicios Básicos', 'EGRESO', 'operacional', 'DEUDOR', 3, id_6_1, false),
    (gen_random_uuid(), p_company_id, '6.1.5', 'Gastos Generales', 'EGRESO', 'operacional', 'DEUDOR', 3, id_6_1, false),
    (gen_random_uuid(), p_company_id, '6.1.6', 'Depreciación', 'EGRESO', 'operacional', 'DEUDOR', 3, id_6_1, false),
    (gen_random_uuid(), p_company_id, '6.1.7', 'Gastos de Marketing', 'EGRESO', 'operacional', 'DEUDOR', 3, id_6_1, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  -- Subcuentas nivel 4 de Gastos Operacionales
  DECLARE
    id_6_1_1 UUID; id_6_1_2 UUID; id_6_1_3 UUID; id_6_1_4 UUID;
    id_6_1_5 UUID; id_6_1_6 UUID; id_6_1_7 UUID;
  BEGIN
    SELECT id INTO id_6_1_1 FROM conta.accounts WHERE company_id = p_company_id AND code = '6.1.1';
    SELECT id INTO id_6_1_2 FROM conta.accounts WHERE company_id = p_company_id AND code = '6.1.2';
    SELECT id INTO id_6_1_3 FROM conta.accounts WHERE company_id = p_company_id AND code = '6.1.3';
    SELECT id INTO id_6_1_4 FROM conta.accounts WHERE company_id = p_company_id AND code = '6.1.4';
    SELECT id INTO id_6_1_5 FROM conta.accounts WHERE company_id = p_company_id AND code = '6.1.5';
    SELECT id INTO id_6_1_6 FROM conta.accounts WHERE company_id = p_company_id AND code = '6.1.6';
    SELECT id INTO id_6_1_7 FROM conta.accounts WHERE company_id = p_company_id AND code = '6.1.7';

    INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
    VALUES
      -- Remuneraciones
      (gen_random_uuid(), p_company_id, '6.1.1.1', 'Sueldos y Salarios', 'EGRESO', 'operacional', 'DEUDOR', 4, id_6_1_1, true),
      (gen_random_uuid(), p_company_id, '6.1.1.2', 'Gratificaciones', 'EGRESO', 'operacional', 'DEUDOR', 4, id_6_1_1, true),
      (gen_random_uuid(), p_company_id, '6.1.1.3', 'Leyes Sociales', 'EGRESO', 'operacional', 'DEUDOR', 4, id_6_1_1, true),
      (gen_random_uuid(), p_company_id, '6.1.1.4', 'Seguro Cesantía', 'EGRESO', 'operacional', 'DEUDOR', 4, id_6_1_1, true),
      -- Honorarios
      (gen_random_uuid(), p_company_id, '6.1.2.1', 'Honorarios Profesionales', 'EGRESO', 'operacional', 'DEUDOR', 4, id_6_1_2, true),
      (gen_random_uuid(), p_company_id, '6.1.2.2', 'Honorarios Técnicos', 'EGRESO', 'operacional', 'DEUDOR', 4, id_6_1_2, true),
      -- Arriendo
      (gen_random_uuid(), p_company_id, '6.1.3.1', 'Arriendo de Oficina', 'EGRESO', 'operacional', 'DEUDOR', 4, id_6_1_3, true),
      (gen_random_uuid(), p_company_id, '6.1.3.2', 'Arriendo de Bodega', 'EGRESO', 'operacional', 'DEUDOR', 4, id_6_1_3, true),
      -- Servicios Básicos
      (gen_random_uuid(), p_company_id, '6.1.4.1', 'Electricidad', 'EGRESO', 'operacional', 'DEUDOR', 4, id_6_1_4, true),
      (gen_random_uuid(), p_company_id, '6.1.4.2', 'Agua', 'EGRESO', 'operacional', 'DEUDOR', 4, id_6_1_4, true),
      (gen_random_uuid(), p_company_id, '6.1.4.3', 'Telefonía e Internet', 'EGRESO', 'operacional', 'DEUDOR', 4, id_6_1_4, true),
      -- Gastos Generales
      (gen_random_uuid(), p_company_id, '6.1.5.1', 'Útiles de Oficina', 'EGRESO', 'operacional', 'DEUDOR', 4, id_6_1_5, true),
      (gen_random_uuid(), p_company_id, '6.1.5.2', 'Gastos de Representación', 'EGRESO', 'operacional', 'DEUDOR', 4, id_6_1_5, true),
      (gen_random_uuid(), p_company_id, '6.1.5.3', 'Seguros', 'EGRESO', 'operacional', 'DEUDOR', 4, id_6_1_5, true),
      (gen_random_uuid(), p_company_id, '6.1.5.4', 'Mantención y Reparaciones', 'EGRESO', 'operacional', 'DEUDOR', 4, id_6_1_5, true),
      (gen_random_uuid(), p_company_id, '6.1.5.5', 'Transporte y Movilización', 'EGRESO', 'operacional', 'DEUDOR', 4, id_6_1_5, true),
      (gen_random_uuid(), p_company_id, '6.1.5.6', 'Otros Gastos Generales', 'EGRESO', 'operacional', 'DEUDOR', 4, id_6_1_5, true),
      -- Depreciación
      (gen_random_uuid(), p_company_id, '6.1.6.1', 'Depreciación del Ejercicio', 'EGRESO', 'operacional', 'DEUDOR', 4, id_6_1_6, true),
      -- Marketing
      (gen_random_uuid(), p_company_id, '6.1.7.1', 'Publicidad y Marketing', 'EGRESO', 'operacional', 'DEUDOR', 4, id_6_1_7, true),
      (gen_random_uuid(), p_company_id, '6.1.7.2', 'Comisiones de Venta', 'EGRESO', 'operacional', 'DEUDOR', 4, id_6_1_7, true)
    ON CONFLICT (company_id, code) DO NOTHING;
  END;


  -- ── CLASE 7 — GASTOS/INGRESOS NO OPERACIONALES ────────────
  id_7 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_7, p_company_id, '7', 'GASTOS NO OPERACIONALES', 'EGRESO', NULL, 'DEUDOR', 1, NULL, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  id_7_1 := gen_random_uuid();
  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES (id_7_1, p_company_id, '7.1', 'Gastos No Operacionales', 'EGRESO', 'no_operacional', 'DEUDOR', 2, id_7, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
  VALUES
    (gen_random_uuid(), p_company_id, '7.1.1', 'Gastos Financieros', 'EGRESO', 'no_operacional', 'DEUDOR', 3, id_7_1, false),
    (gen_random_uuid(), p_company_id, '7.1.2', 'Diferencia de Cambio', 'EGRESO', 'no_operacional', 'DEUDOR', 3, id_7_1, false)
  ON CONFLICT (company_id, code) DO NOTHING;

  DECLARE id_7_1_1 UUID; id_7_1_2 UUID; BEGIN
    SELECT id INTO id_7_1_1 FROM conta.accounts WHERE company_id = p_company_id AND code = '7.1.1';
    SELECT id INTO id_7_1_2 FROM conta.accounts WHERE company_id = p_company_id AND code = '7.1.2';

    INSERT INTO conta.accounts(id, company_id, code, name, type, subtype, nature, level, parent_id, allows_entry)
    VALUES
      (gen_random_uuid(), p_company_id, '7.1.1.1', 'Intereses Bancarios', 'EGRESO', 'no_operacional', 'DEUDOR', 4, id_7_1_1, true),
      (gen_random_uuid(), p_company_id, '7.1.1.2', 'Gastos Bancarios', 'EGRESO', 'no_operacional', 'DEUDOR', 4, id_7_1_1, true),
      (gen_random_uuid(), p_company_id, '7.1.1.3', 'Pérdida en Venta de Activos', 'EGRESO', 'no_operacional', 'DEUDOR', 4, id_7_1_1, true),
      (gen_random_uuid(), p_company_id, '7.1.2.1', 'Diferencia de Cambio', 'EGRESO', 'no_operacional', 'DEUDOR', 4, id_7_1_2, true)
    ON CONFLICT (company_id, code) DO NOTHING;
  END;

END;
$$;

COMMENT ON FUNCTION conta.seed_chart_of_accounts IS
  'Inserta el plan de cuentas estándar chileno IFRS Pymes para una empresa nueva. Idempotente: usar ON CONFLICT DO NOTHING.';


-- =============================================================
-- 10. TRIGGER: Activar módulo → sembrar plan de cuentas
--     Cuando se activa el módulo contabilidad para una empresa,
--     se llama automáticamente a seed_chart_of_accounts.
-- =============================================================

CREATE OR REPLACE FUNCTION conta.on_module_activated()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
  IF NEW.module_slug = 'contabilidad' AND NEW.active = true THEN
    -- Crear período del mes actual si no existe
    INSERT INTO conta.periods(company_id, year, month, status)
    VALUES (
      NEW.company_id,
      EXTRACT(YEAR FROM now())::INT,
      EXTRACT(MONTH FROM now())::INT,
      'open'
    )
    ON CONFLICT (company_id, year, month) DO NOTHING;

    -- Sembrar plan de cuentas base
    PERFORM conta.seed_chart_of_accounts(NEW.company_id);
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_module_activated ON public.module_subscriptions;
CREATE TRIGGER trg_module_activated
  AFTER INSERT OR UPDATE OF active ON public.module_subscriptions
  FOR EACH ROW EXECUTE FUNCTION conta.on_module_activated();


-- =============================================================
-- 11. VISTAS ÚTILES PARA REPORTES
-- =============================================================

-- 11.1 Vista: árbol del plan de cuentas con saldo acumulado
CREATE OR REPLACE VIEW conta.v_account_tree AS
SELECT
  a.id,
  a.company_id,
  a.code,
  a.name,
  a.type,
  a.subtype,
  a.nature,
  a.level,
  a.parent_id,
  a.allows_entry,
  a.cost_center_required,
  a.active,
  p.code  AS parent_code,
  p.name  AS parent_name
FROM conta.accounts a
LEFT JOIN conta.accounts p ON p.id = a.parent_id
ORDER BY a.company_id, a.code;

-- 11.2 Vista: resumen de asientos por período
CREATE OR REPLACE VIEW conta.v_journal_summary AS
SELECT
  je.company_id,
  pr.year,
  pr.month,
  je.id,
  je.number,
  je.date,
  je.glosa,
  je.type,
  je.status,
  SUM(jl.debit)  AS total_debit,
  SUM(jl.credit) AS total_credit,
  COUNT(jl.id)   AS line_count
FROM conta.journal_entries je
JOIN conta.periods         pr ON pr.id = je.period_id
LEFT JOIN conta.journal_lines jl ON jl.entry_id = je.id
GROUP BY je.company_id, pr.year, pr.month, je.id, je.number,
         je.date, je.glosa, je.type, je.status;


-- =============================================================
-- 12. PERMISOS (Supabase usa el rol 'authenticated')
-- =============================================================

GRANT USAGE ON SCHEMA conta TO authenticated;
GRANT ALL   ON ALL TABLES    IN SCHEMA conta TO authenticated;
GRANT ALL   ON ALL SEQUENCES IN SCHEMA conta TO authenticated;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA conta TO authenticated;

-- Para service_role (Edge Functions)
GRANT USAGE ON SCHEMA conta TO service_role;
GRANT ALL   ON ALL TABLES    IN SCHEMA conta TO service_role;
GRANT ALL   ON ALL SEQUENCES IN SCHEMA conta TO service_role;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA conta TO service_role;

-- =============================================================
-- FIN DEL SCHEMA
-- Siguiente paso: ejecutar en Supabase SQL Editor
-- Luego llamar: SELECT conta.seed_chart_of_accounts('<company_id>');
-- O insertar en module_subscriptions y el trigger lo hace solo.
-- =============================================================
