# nextcloud-drive — El "Drive" de web82 (https://drive.web82.es)

Nextcloud autoalojado en **serverC**, con interfaz web tipo Google Drive para ver, subir
y descargar los archivos de **server** (`Server_backup` y `Minecraft_backup`) sin copiarlos:
se montan por **NFS** desde server (`192.168.1.131`) y se exponen dentro de Nextcloud como
**almacenamiento externo**. Multiusuario: el admin crea cuentas (p. ej. Sofía) con sus
carpetas propias. Certificado por Traefik (Let's Encrypt), despliegue desde Portainer con
este repo privado.

## Arquitectura

- `nextcloud-app` (apache): la aplicación. Red `web` (Traefik) + red interna.
- `nextcloud-db` (MariaDB 11.4): base de datos. Solo red interna.
- `nextcloud-redis`: cache/locking. Solo red interna.
- **Datos propios de Nextcloud** (usuarios, config, BD de archivos): volumen local
  `${NEXTCLOUD_DIR}/{html,db}` en serverC → se replica a serverC2 por la HA del homelab.
- **Archivos de server**: NO se copian. Vienen por NFS (`/mnt/nfs-server_backup` y
  `/mnt/nfs-minecraft_backup` del host, montados en el contenedor en `/mnt/server_backup`
  y `/mnt/minecraft_backup`) y se añaden como *External Storage* de tipo *Local* desde el panel.

## Puesta en marcha desde cero

1. **Requisito previo (una vez):** en `server` (.131) hay un servidor NFS que exporta
   `/mnt/Server_backup` y `/mnt/Minecraft_backup` (RW) hacia serverC y serverC2. En serverC
   y serverC2 están montados en `/mnt/nfs-server_backup` y `/mnt/nfs-minecraft_backup`
   (ver INFRA.md §5/§12). Sin eso, el almacenamiento externo aparece vacío/no disponible.
2. Copia `.env.example` a `.env` y rellena todas las contraseñas (largas y aleatorias) y el dominio.
3. Crea la carpeta de datos: `mkdir -p ${NEXTCLOUD_DIR}/{html,db}`.
4. Levanta: `docker compose --env-file .env up -d` (o despliega el stack en Portainer apuntando a este repo).
5. Asegura el DNS: `drive.web82.es` → IP pública (proxied en Cloudflare, gestionado por `cf-unblock`).
6. Entra en `https://drive.web82.es` con el usuario/contraseña de admin del `.env`.
7. **Activa el almacenamiento externo:** Apps → activa *External storage support* → Administración →
   *Almacenamiento externo* → añade dos carpetas *Local*:
   - `Server_backup` → `/mnt/server_backup`
   - `Minecraft_backup` → `/mnt/minecraft_backup`
   Marca disponibilidad para los usuarios/grupos que quieras.
8. **Usuarios:** Administración → Usuarios → *Nuevo usuario* (p. ej. `sofia`), con su cuota y grupos.
   Cada usuario tiene su carpeta propia privada; el almacenamiento externo se comparte según permisos.

## Avisos de seguridad para carpetas sensibles

`copiaseguridad/` y `Documentos/` (dentro de `Server_backup`) son datos personales importantes.
Se recomienda, desde el panel, **restringir su borrado** (compartir en solo lectura para los
usuarios normales, o dejarlas solo accesibles al admin). Ver INFRA.md §5 (incidente de borrado de 2026-11-22).

## Notas

- Si `server` se apaga o la red falla, el almacenamiento externo deja de estar disponible
  (es intencionado: no hay copia en serverC). Nextcloud sigue funcionando para los datos propios.
- La HA del homelab (serverC2) cubre la **aplicación** (BD + config + usuarios), no los archivos
  de server (que viven solo en server y se sirven por NFS; serverC2 monta el mismo NFS).
