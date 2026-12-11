-- The language emails and pushes are written in (docs/i18n.md): set by the apps whenever the
-- UI language changes; NULL writes English. Removal requests keep the sender's language for the
-- decision email.
ALTER TABLE accounts ADD COLUMN language varchar(35);
ALTER TABLE removal_notices ADD COLUMN language varchar(35);
