# Service média BCR (photos : filigrane, aperçus, téléchargement acheté). Contexte de construction : backend/
#   docker build -t bcr-media backend
# Cloud Run fournit PORT et le HTTPS. Les secrets (BCR_STORAGE_SECRET…) se posent dans la console, jamais dans l'image.
FROM node:24-slim
WORKDIR /app
COPY media/package.json media/package-lock.json media/
RUN cd media && npm ci --omit=dev --no-audit --no-fund && npm cache clean --force
COPY analytics/performance.mjs analytics/
COPY media/assets media/assets
COPY media/media.mjs media/processing.mjs media/server.mjs media/video.mjs media/notify.mjs media/analyst.mjs media/apple.mjs media/
# Site BCR Photos autorisé à télécharger depuis le navigateur (CORS). Une variable posée dans Cloud Run la remplace.
ENV NODE_ENV=production BCR_MEDIA_HOST=0.0.0.0 BCR_MEDIA_ORIGINS=https://bcrapp.ca
USER node
CMD ["node", "media/server.mjs"]
