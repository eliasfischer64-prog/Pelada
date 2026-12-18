-- Atualiza a pontuação semanal da fila para a tabela oficial 10/8/6/4/2.
-- Mantém elegibilidade: ZAP aprovado, sem convidados e sem ADMs.
-- Goleiros seguem a faixa correspondente à posição na fila.
DO $migration$
DECLARE
  v_definition text;
  v_old text;
BEGIN
  v_definition := pg_get_functiondef('private.reset_pelada_queue_with_notice()'::regprocedure);

  v_old := $old$
    SELECT server_id, normalized_name, display_name,
           'queue_first4_points'::text AS event_type,
           0::integer AS days_delta, -10::integer AS points_delta
      FROM ranked_eligible
     WHERE queue_position BETWEEN 1 AND 4
  $old$;
  IF position(v_old in v_definition) = 0 THEN RAISE EXCEPTION 'Faixa 1-4 não encontrada'; END IF;
  v_definition := replace(v_definition, v_old, replace(v_old, '-10::integer', '10::integer'));

  v_old := $old$
    SELECT server_id, normalized_name, display_name,
           'queue_5_8_points'::text AS event_type,
           0::integer AS days_delta, -7::integer AS points_delta
      FROM ranked_eligible
     WHERE queue_position BETWEEN 5 AND 8
  $old$;
  IF position(v_old in v_definition) = 0 THEN RAISE EXCEPTION 'Faixa 5-8 não encontrada'; END IF;
  v_definition := replace(v_definition, v_old, replace(v_old, '-7::integer', '8::integer'));

  v_old := $old$
    SELECT server_id, normalized_name, display_name,
           'queue_9_12_points'::text AS event_type,
           0::integer AS days_delta, -4::integer AS points_delta
      FROM ranked_eligible
     WHERE queue_position BETWEEN 9 AND 12
  $old$;
  IF position(v_old in v_definition) = 0 THEN RAISE EXCEPTION 'Faixa 9-12 não encontrada'; END IF;
  v_definition := replace(v_definition, v_old, replace(v_old, '-4::integer', '6::integer'));

  v_old := $old$
    SELECT server_id, normalized_name, display_name,
           'queue_13_16_points'::text AS event_type,
           0::integer AS days_delta, -1::integer AS points_delta
      FROM ranked_eligible
     WHERE queue_position BETWEEN 13 AND 16
  $old$;
  IF position(v_old in v_definition) = 0 THEN RAISE EXCEPTION 'Faixa 13-16 não encontrada'; END IF;
  v_definition := replace(v_definition, v_old,
    replace(v_old, '-1::integer', '4::integer') || $new$
    UNION ALL
    SELECT server_id, normalized_name, display_name,
           'queue_17_20_points'::text AS event_type,
           0::integer AS days_delta, 2::integer AS points_delta
      FROM ranked_eligible
     WHERE queue_position BETWEEN 17 AND 20
  $new$);

  v_definition := replace(v_definition, '(-10 pontos)', '(+10 pontos)');
  v_definition := replace(v_definition, '(-7 pontos)', '(+8 pontos)');
  v_definition := replace(v_definition, '(-4 pontos)', '(+6 pontos)');
  v_definition := replace(v_definition, '(-1 ponto)', '(+4 pontos)');
  v_definition := replace(v_definition,
    '           ELSE inserted.event_type',
    '           WHEN ''queue_17_20_points'' THEN ''Pontuação da fila: 17º ao 20º colocado (+2 pontos)'' ' || E'\n' ||
    '           ELSE inserted.event_type');

  EXECUTE v_definition;
END;
$migration$;
