-- timestamps_are_utc 列だけを外す。記録時刻の値は残す。

begin;

alter table public.food_entries drop column if exists timestamps_are_utc;
alter table public.exercise_entries drop column if exists timestamps_are_utc;
alter table public.weight_entries drop column if exists timestamps_are_utc;
alter table public.alcohol_entries drop column if exists timestamps_are_utc;
alter table public.health_snapshots drop column if exists timestamps_are_utc;
alter table public.saved_foods drop column if exists timestamps_are_utc;
alter table public.meal_templates drop column if exists timestamps_are_utc;
alter table public.meal_template_items drop column if exists timestamps_are_utc;
alter table public.workout_templates drop column if exists timestamps_are_utc;

commit;
