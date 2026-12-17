-- Histórico da alteração aplicada no Supabase.
CREATE OR REPLACE FUNCTION private.reset_pelada_queue_with_notice()
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
DECLARE
  v_week_start date := date_trunc('week', timezone('America/Fortaleza', now()))::date;
  v_claimed boolean := false;
BEGIN
  INSERT INTO private.pelada_weekly_point_closures(server_id, week_start)
  VALUES ('servidor-01', v_week_start)
  ON CONFLICT (server_id, week_start) DO NOTHING
  RETURNING true INTO v_claimed;
  IF NOT coalesce(v_claimed, false) THEN RETURN; END IF;
  PERFORM set_config('app.pelada_cleanup','on',true);

  -- Somente ZAP aprovados, não convidados; ADMs não contam.
  -- Goleiros recebem apenas a faixa da posição. Pontos não alteram dias de promoção.
  WITH eligible AS (
    SELECT q.player_id, q.arrived_at, q.queue_order,
           p.normalized_name, p.name AS display_name, na.server_id
      FROM public.pelada_queue q
      JOIN public.pelada_players p ON p.id=q.player_id AND p.server_id=q.server_id
      JOIN public.pelada_name_access na
        ON na.normalized_name=p.normalized_name AND na.server_id=p.server_id
       AND na.status='approved' AND na.entry_category='ZAP'
     WHERE q.server_id='servidor-01' AND coalesce(q.is_guest,false)=false
       AND q.arrived_at >= ((v_week_start::timestamp + interval '12 hours') AT TIME ZONE 'America/Fortaleza')
       AND q.arrived_at < (((v_week_start::timestamp + interval '6 days 9 hours')) AT TIME ZONE 'America/Fortaleza')
  ),
  ranked_eligible AS (
    SELECT eligible.*,
           row_number() OVER (ORDER BY queue_order ASC NULLS LAST, arrived_at ASC, player_id) AS queue_position
      FROM eligible
  ),
  awards AS (
    SELECT server_id,normalized_name,display_name,'queue_first4_points'::text AS event_type,0::integer AS days_delta,-10::integer AS points_delta
      FROM ranked_eligible WHERE queue_position BETWEEN 1 AND 4
    UNION ALL
    SELECT server_id,normalized_name,display_name,'queue_5_8_points',0,-7
      FROM ranked_eligible WHERE queue_position BETWEEN 5 AND 8
    UNION ALL
    SELECT server_id,normalized_name,display_name,'queue_9_12_points',0,-4
      FROM ranked_eligible WHERE queue_position BETWEEN 9 AND 12
    UNION ALL
    SELECT server_id,normalized_name,display_name,'queue_13_16_points',0,-1
      FROM ranked_eligible WHERE queue_position BETWEEN 13 AND 16
  ),
  inserted AS (
    INSERT INTO private.pelada_level_point_events
      (server_id,week_start,normalized_name,display_name,event_type,days_delta,points_delta)
    SELECT server_id,v_week_start,normalized_name,display_name,event_type,days_delta,points_delta
      FROM awards
    ON CONFLICT (server_id,week_start,normalized_name,event_type) DO NOTHING
    RETURNING server_id,normalized_name,display_name,event_type,days_delta,points_delta
  )
  INSERT INTO public.pelada_system_movements
    (event_type,person_name,occurred_at,server_id,entry_category,actor_name,actor_category,points_delta,days_delta,movement_detail)
  SELECT 'points_awarded',display_name,now(),server_id,'PONTOS','Sistema automático','SISTEMA',points_delta,days_delta,
    CASE event_type
      WHEN 'queue_first4_points' THEN 'Pontuação da fila: 1º ao 4º colocado (-10 pontos)'
      WHEN 'queue_5_8_points' THEN 'Pontuação da fila: 5º ao 8º colocado (-7 pontos)'
      WHEN 'queue_9_12_points' THEN 'Pontuação da fila: 9º ao 12º colocado (-4 pontos)'
      WHEN 'queue_13_16_points' THEN 'Pontuação da fila: 13º ao 16º colocado (-1 ponto)'
      ELSE event_type END
    FROM inserted;

  -- Mantém as regras independentes de presença/ausência por quatro semanas.
  WITH streak_awards AS (
    SELECT na.server_id,na.normalized_name,na.display_name,
      CASE WHEN EXISTS (SELECT 1 FROM private.pelada_level_attendance a
        WHERE a.server_id=na.server_id AND a.week_start=v_week_start AND a.normalized_name=na.normalized_name)
        THEN 'presence_bonus' ELSE 'absence_penalty' END AS event_type,
      CASE WHEN EXISTS (SELECT 1 FROM private.pelada_level_attendance a
        WHERE a.server_id=na.server_id AND a.week_start=v_week_start AND a.normalized_name=na.normalized_name)
        THEN -5 ELSE 5 END AS days_delta
    FROM public.pelada_name_access na
    WHERE na.server_id='servidor-01' AND na.status='approved' AND na.entry_category='ZAP'
      AND (
        (EXISTS (SELECT 1 FROM private.pelada_level_attendance a WHERE a.server_id=na.server_id AND a.week_start=v_week_start AND a.normalized_name=na.normalized_name)
          AND coalesce(na.level_presence_streak,0)+1>=4)
        OR
        (NOT EXISTS (SELECT 1 FROM private.pelada_level_attendance a WHERE a.server_id=na.server_id AND a.week_start=v_week_start AND a.normalized_name=na.normalized_name)
          AND coalesce(na.level_absence_streak,0)+1>=4)
      )
  ),
  inserted_streak AS (
    INSERT INTO private.pelada_level_point_events
      (server_id,week_start,normalized_name,display_name,event_type,days_delta,points_delta)
    SELECT server_id,v_week_start,normalized_name,display_name,event_type,days_delta,days_delta
      FROM streak_awards
    ON CONFLICT (server_id,week_start,normalized_name,event_type) DO NOTHING
    RETURNING server_id,normalized_name,display_name,event_type,days_delta,points_delta
  )
  INSERT INTO public.pelada_system_movements
    (event_type,person_name,occurred_at,server_id,entry_category,actor_name,actor_category,points_delta,days_delta,movement_detail)
  SELECT 'points_awarded',display_name,now(),server_id,'PONTOS','Sistema automático','SISTEMA',points_delta,days_delta,
    CASE event_type WHEN 'presence_bonus' THEN 'Benefício por presença em 4 semanas'
      WHEN 'absence_penalty' THEN 'Penalidade por ausência em 4 semanas' ELSE event_type END
    FROM inserted_streak;

  UPDATE public.pelada_name_access na
     SET level_absence_streak=CASE WHEN EXISTS (SELECT 1 FROM private.pelada_level_attendance a
       WHERE a.server_id=na.server_id AND a.week_start=v_week_start AND a.normalized_name=na.normalized_name)
       THEN 0 ELSE coalesce(na.level_absence_streak,0)+1 END,
         level_presence_streak=CASE WHEN EXISTS (SELECT 1 FROM private.pelada_level_attendance a
       WHERE a.server_id=na.server_id AND a.week_start=v_week_start AND a.normalized_name=na.normalized_name)
       THEN coalesce(na.level_presence_streak,0)+1 ELSE 0 END,
         level_absence_days=greatest(0,coalesce(na.level_absence_days,0)+CASE
           WHEN NOT EXISTS (SELECT 1 FROM private.pelada_level_attendance a WHERE a.server_id=na.server_id AND a.week_start=v_week_start AND a.normalized_name=na.normalized_name)
             AND coalesce(na.level_absence_streak,0)+1>=4 THEN 5
           WHEN EXISTS (SELECT 1 FROM private.pelada_level_attendance a WHERE a.server_id=na.server_id AND a.week_start=v_week_start AND a.normalized_name=na.normalized_name)
             AND coalesce(na.level_presence_streak,0)+1>=4 THEN -5 ELSE 0 END)
   WHERE na.server_id='servidor-01' AND na.status='approved' AND na.entry_category='ZAP';

  UPDATE public.pelada_name_access SET level_absence_streak=0
   WHERE server_id='servidor-01' AND status='approved' AND entry_category='ZAP' AND level_absence_streak>=4;
  UPDATE public.pelada_name_access SET level_presence_streak=0
   WHERE server_id='servidor-01' AND status='approved' AND entry_category='ZAP' AND level_presence_streak>=4;
  DELETE FROM private.pelada_level_attendance WHERE server_id='servidor-01' AND week_start<=v_week_start;
  PERFORM private.notify_pelada_schedule('Pelada Online 2027',
    'A lista foi reiniciada. A entrada será liberada na segunda-feira às 12:00.','pelada-weekly-reset');
  DELETE FROM public.pelada_queue WHERE server_id='servidor-01';
  DELETE FROM public.pelada_removal_logs WHERE server_id='servidor-01';
END;
$function$;
