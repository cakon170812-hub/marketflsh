begin;

do $migration$
declare
  voice_function regprocedure;
  source text;
  old_window constant text := 'interval ''48 hours''';
  new_window constant text := 'interval ''7 days''';
begin
  foreach voice_function in array array[
    'public.dfc_domino_read_voice(bigint,uuid)'::regprocedure,
    'public.dfc_domino_voice_history(bigint)'::regprocedure
  ] loop
    source := pg_get_functiondef(voice_function);
    if (length(source)-length(replace(source,old_window,'')))<>length(old_window) then
      raise exception 'No se reconoció el plazo de voz de %',voice_function;
    end if;
    execute replace(source,old_window,new_window);
  end loop;
end;
$migration$;

commit;
