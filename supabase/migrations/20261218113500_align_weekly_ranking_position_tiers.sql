-- Alinha a pontuação semanal exibida no ranking e sincronizada ao histórico acumulado.
-- A pontuação do dado continua substituindo a pontuação da posição, conforme regra já existente.
DO $migration$
DECLARE
  v_definition text;
BEGIN
  v_definition := pg_get_functiondef('public.refresh_pelada_weekly_level_ranking()'::regprocedure);

  IF position('when r.position between 5 and 9 then 8' in v_definition) = 0
     OR position('when r.position between 10 and 14 then 6' in v_definition) = 0
     OR position('when r.position between 15 and 19 then 4' in v_definition) = 0
     OR position('when r.position between 20 and 24 then 2' in v_definition) = 0 THEN
    RAISE EXCEPTION 'Faixas antigas do ranking semanal não encontradas';
  END IF;

  v_definition := replace(v_definition, 'when r.position between 5 and 9 then 8', 'when r.position between 5 and 8 then 8');
  v_definition := replace(v_definition, 'when r.position between 10 and 14 then 6', 'when r.position between 9 and 12 then 6');
  v_definition := replace(v_definition, 'when r.position between 15 and 19 then 4', 'when r.position between 13 and 16 then 4');
  v_definition := replace(v_definition, 'when r.position between 20 and 24 then 2', 'when r.position between 17 and 20 then 2');

  EXECUTE v_definition;
END;
$migration$;
