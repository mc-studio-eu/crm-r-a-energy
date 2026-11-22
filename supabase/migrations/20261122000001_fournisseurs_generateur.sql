-- Mint et OHM figurent déjà au référentiel du CRM sous les codes mint et ohm.
-- Conserver les noms et statuts déjà paramétrés, y compris les désactivations.
insert into public.fournisseurs (code, nom) values
  ('edf', 'EDF'),
  ('engie', 'Engie'),
  ('totalenergies', 'TotalEnergies'),
  ('eni_plenitude', 'Eni / Plenitude'),
  ('alpiq', 'Alpiq'),
  ('iberdrola', 'Iberdrola'),
  ('octopus_energy', 'Octopus Energy'),
  ('ekwateur', 'Ekwateur'),
  ('ilek', 'Ilek'),
  ('elmy', 'Elmy'),
  ('alterna_energie', 'Alterna Énergie'),
  ('wekiwi', 'Wekiwi'),
  ('primeo_energie', 'Primeo Énergie'),
  ('gaz_de_bordeaux', 'Gaz de Bordeaux'),
  ('dyneff', 'Dyneff')
on conflict do nothing;
