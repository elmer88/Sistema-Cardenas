-- IMPORTACIONES CARDENAS - ACTUALIZACION DE REGISTRAR_VENTA
-- Ejecutar en Supabase SQL Editor. Conserva la validacion de usuario y el descuento de stock.
-- La funcion recibe ahora DNI y nombre del cliente, ademas de los detalles del carrito.

CREATE OR REPLACE FUNCTION public.registrar_venta(
    p_detalles jsonb,
    p_cliente_dni text,
    p_cliente_nombre text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
    v_item jsonb;
    v_producto record;
    v_detalles jsonb := '[]'::jsonb;
    v_total numeric := 0;
    v_cantidad integer;
    v_venta record;
    v_dni text;
    v_nombre text;
BEGIN
    IF auth.uid() IS NULL
       OR auth.uid() <> '5d42e112-f1c7-4476-98a6-587329068fc3'::uuid THEN
        RAISE EXCEPTION 'Usuario no autorizado';
    END IF;

    IF jsonb_typeof(p_detalles) <> 'array'
       OR jsonb_array_length(p_detalles) = 0 THEN
        RAISE EXCEPTION 'El carrito está vacío';
    END IF;

    v_dni := NULLIF(trim(p_cliente_dni), '');
    v_nombre := NULLIF(trim(p_cliente_nombre), '');

    IF v_dni IS NOT NULL AND v_dni !~ '^[0-9]{8}$' THEN
        RAISE EXCEPTION 'El DNI debe contener exactamente 8 dígitos';
    END IF;

    FOR v_item IN
        SELECT value FROM jsonb_array_elements(p_detalles)
    LOOP
        v_cantidad := (v_item->>'quantity')::integer;
        IF v_cantidad <= 0 THEN
            RAISE EXCEPTION 'Cantidad inválida';
        END IF;

        SELECT id, "NOMBRE", "CODIGO", "PRECIO", "STOCK"
        INTO v_producto
        FROM public."PRODUCTOS"
        WHERE id = (v_item->>'id')::bigint
        FOR UPDATE;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'Producto no encontrado';
        END IF;

        IF v_producto."STOCK" < v_cantidad THEN
            RAISE EXCEPTION 'Stock insuficiente: %', v_producto."NOMBRE";
        END IF;

        UPDATE public."PRODUCTOS"
        SET "STOCK" = "STOCK" - v_cantidad
        WHERE id = v_producto.id;

        v_total := v_total + (v_producto."PRECIO" * v_cantidad);

        v_detalles := v_detalles || jsonb_build_array(
            jsonb_build_object(
                'name', v_producto."NOMBRE",
                'code', v_producto."CODIGO",
                'price', v_producto."PRECIO",
                'quantity', v_cantidad,
                'subtotal', v_producto."PRECIO" * v_cantidad
            )
        );
    END LOOP;

    INSERT INTO public.historial_ventas
        (fecha, total_ventas, detalles, cliente_dni, cliente_nombre)
    VALUES
        (now(), v_total, v_detalles, v_dni, v_nombre)
    RETURNING id, fecha, total_ventas, detalles, cliente_dni, cliente_nombre
    INTO v_venta;

    RETURN jsonb_build_object(
        'id', v_venta.id,
        'fecha', v_venta.fecha,
        'total', v_venta.total_ventas,
        'detalles', v_venta.detalles,
        'cliente_dni', v_venta.cliente_dni,
        'cliente_nombre', v_venta.cliente_nombre
    );
END;
$function$;

GRANT EXECUTE ON FUNCTION public.registrar_venta(jsonb, text, text) TO authenticated;
