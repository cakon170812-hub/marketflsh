-- Corrección 01/38: el abono contable interno no es un RPC de clientes.
-- Los procesos de inicio de mano y liquidación conservan sus funciones
-- SECURITY DEFINER, propiedad de postgres; el servicio backend conserva su permiso.
REVOKE EXECUTE ON FUNCTION public.rf_domino_credit_admin_v11(numeric,text,text,uuid) FROM PUBLIC,anon,authenticated;
-- Evitar que la API conserve el catálogo de permisos anterior.
NOTIFY pgrst, 'reload schema';
