INSERT INTO subjects (id, name, category) VALUES
  ('sub_mathematics', 'Mathematics', 'Mathematics'),
  ('sub_algebra', 'Algebra', 'Mathematics'),
  ('sub_calculus', 'Calculus', 'Mathematics'),
  ('sub_geometry', 'Geometry', 'Mathematics'),
  ('sub_statistics', 'Statistics', 'Mathematics'),
  ('sub_physics', 'Physics', 'Science'),
  ('sub_chemistry', 'Chemistry', 'Science'),
  ('sub_biology', 'Biology', 'Science'),
  ('sub_english', 'English', 'Languages'),
  ('sub_filipino', 'Filipino', 'Languages'),
  ('sub_ielts', 'IELTS', 'Languages'),
  ('sub_programming', 'Programming', 'Technology'),
  ('sub_python', 'Python', 'Technology'),
  ('sub_web', 'Web Development', 'Technology'),
  ('sub_accounting', 'Accounting', 'Business'),
  ('sub_economics', 'Economics', 'Business')
ON CONFLICT (id) DO NOTHING;
