# BCR · Site d'administration

Site web réservé aux administrateurs de BCR (production en ligne, staging en local). Guide complet : [docs/site-admin.md](../docs/site-admin.md).

```sh
cp .env.example .env.local   # mettre la clé publiable du staging
npm install
npm run dev                  # http://localhost:5173
npm test                     # tests Vitest
npm run build                # paquet de production dans dist/
```

Connexion avec le compte BCR, puis code 2FA (inscrit au premier passage). Les droits viennent du serveur : rôle `admin` en base et session 2FA.
