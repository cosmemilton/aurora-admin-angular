FROM node:24-bookworm-slim AS build
WORKDIR /src
COPY package.json package-lock.json ./
RUN npm ci --no-audit --no-fund
COPY . .
RUN npm run build:deploy && mkdir -p /out && cp -a dist/aurora-admin-angular/browser/. /out/ && test -s /out/index.html

FROM nginxinc/nginx-unprivileged:alpine
COPY deploy/nginx.conf /etc/nginx/nginx.conf
COPY --from=build /out/ /usr/share/nginx/html/aurora-admin-angular/
USER 101:101
EXPOSE 8080
ENTRYPOINT []
CMD ["nginx", "-g", "daemon off;"]
