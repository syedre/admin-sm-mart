-- Additive purchase tracking for SM mart.
-- Existing order, cancellation, POS and stock functions are intentionally untouched.

CREATE TABLE IF NOT EXISTS public.inventory_purchases (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    transaction_id uuid NOT NULL UNIQUE
        REFERENCES public.inventory_transactions(id),
    product_id uuid NOT NULL REFERENCES public.products(product_id),
    variant_id uuid NOT NULL REFERENCES public.product_variants(variant_id),
    supplier_name text NOT NULL,
    invoice_number text,
    purchase_date date NOT NULL DEFAULT CURRENT_DATE,
    purchase_quantity numeric(14,3) NOT NULL CHECK (purchase_quantity > 0),
    unit_cost numeric(12,2) CHECK (unit_cost IS NULL OR unit_cost >= 0),
    total_cost numeric(14,2),
    notes text,
    created_by uuid REFERENCES auth.users(id),
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_inventory_purchases_date
    ON public.inventory_purchases(purchase_date DESC, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_inventory_purchases_product
    ON public.inventory_purchases(product_id, purchase_date DESC);

ALTER TABLE public.inventory_purchases ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admin can view inventory purchases"
    ON public.inventory_purchases;

CREATE POLICY "Admin can view inventory purchases"
ON public.inventory_purchases
FOR SELECT TO authenticated
USING (
    lower(coalesce(auth.jwt() ->> 'email', '')) = 'admin@gmail.com'
);

GRANT SELECT ON public.inventory_purchases TO authenticated;

CREATE OR REPLACE FUNCTION public.record_inventory_purchase(
    p_product_id uuid,
    p_variant_id uuid,
    p_quantity numeric,
    p_supplier_name text,
    p_invoice_number text DEFAULT NULL,
    p_purchase_date date DEFAULT CURRENT_DATE,
    p_unit_cost numeric DEFAULT NULL,
    p_notes text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_product record;
    v_variant record;
    v_primary_conversion numeric(14,3);
    v_before numeric(14,3);
    v_added numeric(14,3);
    v_after numeric(14,3);
    v_new_stock numeric;
    v_transaction_id uuid;
    v_purchase_id uuid;
BEGIN
    IF lower(coalesce(auth.jwt() ->> 'email', '')) <> 'admin@gmail.com' THEN
        RAISE EXCEPTION 'Unauthorized';
    END IF;

    IF p_quantity IS NULL OR p_quantity <= 0 THEN
        RAISE EXCEPTION 'Purchase quantity must be greater than zero';
    END IF;

    IF nullif(trim(coalesce(p_supplier_name, '')), '') IS NULL THEN
        RAISE EXCEPTION 'Supplier name is required';
    END IF;

    IF p_unit_cost IS NOT NULL AND p_unit_cost < 0 THEN
        RAISE EXCEPTION 'Unit cost cannot be negative';
    END IF;

    SELECT *
    INTO v_product
    FROM public.products
    WHERE product_id = p_product_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Product not found';
    END IF;

    SELECT *
    INTO v_variant
    FROM public.product_variants
    WHERE variant_id = p_variant_id
      AND product_id = p_product_id
      AND is_active = true
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Active variant not found for this product';
    END IF;

    IF v_variant.inventory_quantity_per_pack IS NULL
       OR v_variant.inventory_quantity_per_pack <= 0 THEN
        RAISE EXCEPTION 'Invalid variant inventory conversion';
    END IF;

    SELECT inventory_quantity_per_pack
    INTO v_primary_conversion
    FROM public.product_variants
    WHERE product_id = p_product_id
      AND is_active = true
    ORDER BY sort_order, created_at
    LIMIT 1;

    IF NOT FOUND OR v_primary_conversion IS NULL OR v_primary_conversion <= 0 THEN
        RAISE EXCEPTION 'Primary variant conversion is invalid';
    END IF;

    v_before := coalesce(v_product.inventory_quantity, 0);
    v_added := p_quantity * v_variant.inventory_quantity_per_pack;
    v_after := v_before + v_added;
    v_new_stock := floor(v_after / v_primary_conversion);

    UPDATE public.products
    SET inventory_quantity = v_after,
        stock_quantity = v_new_stock
    WHERE product_id = p_product_id;

    INSERT INTO public.inventory_transactions (
        product_id,
        variant_id,
        transaction_type,
        quantity_change,
        quantity_before,
        quantity_after,
        reference_id,
        notes,
        created_by
    )
    VALUES (
        p_product_id,
        p_variant_id,
        'purchase',
        v_added,
        v_before,
        v_after,
        NULL,
        nullif(trim(coalesce(p_notes, '')), ''),
        auth.uid()
    )
    RETURNING id INTO v_transaction_id;

    INSERT INTO public.inventory_purchases (
        transaction_id,
        product_id,
        variant_id,
        supplier_name,
        invoice_number,
        purchase_date,
        purchase_quantity,
        unit_cost,
        total_cost,
        notes,
        created_by
    )
    VALUES (
        v_transaction_id,
        p_product_id,
        p_variant_id,
        trim(p_supplier_name),
        nullif(trim(coalesce(p_invoice_number, '')), ''),
        coalesce(p_purchase_date, CURRENT_DATE),
        p_quantity,
        p_unit_cost,
        CASE WHEN p_unit_cost IS NULL THEN NULL ELSE round(p_quantity * p_unit_cost, 2) END,
        nullif(trim(coalesce(p_notes, '')), ''),
        auth.uid()
    )
    RETURNING id INTO v_purchase_id;

    RETURN jsonb_build_object(
        'success', true,
        'purchase_id', v_purchase_id,
        'transaction_id', v_transaction_id,
        'inventory_added', v_added,
        'inventory_before', v_before,
        'inventory_after', v_after,
        'stock_quantity', v_new_stock
    );
END;
$$;

REVOKE ALL ON FUNCTION public.record_inventory_purchase(
    uuid, uuid, numeric, text, text, date, numeric, text
) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.record_inventory_purchase(
    uuid, uuid, numeric, text, text, date, numeric, text
) TO authenticated;
