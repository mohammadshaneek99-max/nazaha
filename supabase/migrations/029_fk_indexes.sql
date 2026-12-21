-- 029: foreign-key indexes (scale to tens of thousands of students; faster cascades)
create index if not exists auth_sessions_device_idx on nazaha.auth_sessions(device_id);
create index if not exists events_actor_idx on nazaha.events(actor_id);
create index if not exists exams_created_by_idx on nazaha.exams(created_by);
create index if not exists exams_hall_idx on nazaha.exams(hall_id);
create index if not exists exams_proctor_idx on nazaha.exams(proctor_id);
create index if not exists medical_exceptions_created_by_idx on nazaha.medical_exceptions(created_by);
create index if not exists session_proctors_account_idx on nazaha.session_proctors(account_id);
create index if not exists session_students_checked_in_by_idx on nazaha.session_students(checked_in_by);
create index if not exists session_students_device_idx on nazaha.session_students(device_id);
create index if not exists session_students_account_idx on nazaha.session_students(account_id);
create index if not exists sessions_exam_idx on nazaha.sessions(exam_id);
create index if not exists sessions_opened_by_idx on nazaha.sessions(opened_by);
create index if not exists sessions_inst_created_idx on nazaha.sessions(institution_id, created_at desc);
