GhostCal 1.9.2 pour Mac apporte le chiffrement post-quantique : elle sait ouvrir les clés hybrides X25519 + ML-KEM-768 que crée le serveur depuis la v0.3.0. Les versions 1.8 ne le savent pas.

**Chiffrement post-quantique.** Le cœur cryptographique de la suite est celui de `ghostsuite` à jour, qui scelle et ouvre le format hybride (`v: 2`). Ce qui a été scellé avant s'ouvre comme avant.

**Publication.** C'est la première version construite, signée en Developer ID, notarisée et publiée par la CI, et non plus depuis un poste.

Sur iPhone, iPad et Android, GhostCal passe aux nouvelles applications natives 2.0 : cette version ne concerne que le Mac.

Les 1.9.0 et 1.9.1 n'ont pas été publiées : leur construction en CI échouait à la signature, corrigée par !44 à !52.
