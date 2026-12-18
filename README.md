# CloudOpsDocker — tu propio «Google Drive» autoalojado

[Nextcloud](https://nextcloud.com) con **Traefik** como proxy inverso (HTTPS automático), **servidor SMTP propio**
para recuperar contraseñas y avisar de altas, **registro con aprobación** limitado a los dominios que tú quieras y
**una carpeta por usuario** en otro equipo de la red (por NFS), sin copiar archivos entre servidores.

Es lo que corre en `https://drive.web82.es`. El artículo con todas las explicaciones y capturas está en
<https://www.web82.es/html/SysAdmin/drive.html>.

## Ventajas

- **Tus datos en tu casa**, con interfaz web tipo Google Drive y apps de escritorio y móvil.
- **Sin duplicar archivos:** el disco de otro servidor se monta por NFS y Nextcloud lo muestra como almacenamiento externo.
  Lo que sí ocupa espacio en el servidor del Drive son los datos propios de Nextcloud: la base de datos crece con el
  índice de archivos (≈1,3 GB con millón y medio de archivos indexados), y `data/` guarda miniaturas, papelera y subidas
  en curso. Cuenta con unos pocos GB, no con los cientos que tengan tus archivos.
- **Multiusuario:** cada amigo se registra con su correo, tú lo apruebas y tiene su carpeta (`usuarios/<nombre>/`).
  Tú, como admin, ves todas; ellos solo la suya.
- **Alta disponibilidad barata:** si el servidor principal cae, uno de reserva levanta el Drive con los usuarios y la
  configuración (volcado de la base de datos cada 30 min; los archivos no se mueven porque viven en el NFS).
- Todo se despliega desde Git (Portainer o `docker compose`), con las contraseñas fuera del repositorio.

## Arquitectura

```
Internet ──► Traefik (443, Let's Encrypt) ──► nextcloud-app (apache) ──► nextcloud-db (MariaDB)
                                                     │                  └► nextcloud-redis (cache y bloqueos)
                                                     └─ /mnt/server_backup  ◄── NFS ◄── servidor de archivos
Correo saliente: nextcloud-app ──► servidor SMTP (587, STARTTLS)
```

| Contenedor | Función | Redes |
|---|---|---|
| `nextcloud-app` | la aplicación | `web` (Traefik) + interna |
| `nextcloud-db` | MariaDB 11.4 | solo interna |
| `nextcloud-redis` | cache y file locking | solo interna |

## Requisitos

- Docker con compose v2.
- Un **Traefik** en una red Docker externa llamada `web`, con un *certresolver* llamado `myresolver`
  (por ejemplo [BlackOpsDocker](https://github.com/Anthonyx82/BlackOpsDocker)).
- Un **servidor SMTP** con un buzón para enviar (por ejemplo [MailOpsDocker](https://github.com/Anthonyx82/MailOpsDocker),
  basado en docker-mailserver). Sin SMTP no hay recuperación de contraseña ni avisos de registro.
- Opcional: un servidor de archivos con NFS (ver más abajo).

## Puesta en marcha desde cero

1. Copia `.env.example` a `.env` y rellena contraseñas largas y aleatorias (nunca subas el `.env`).
2. Crea la carpeta de datos: `mkdir -p ${NEXTCLOUD_DIR}/{html,db}`.
3. Arranca: `docker compose --env-file .env up -d` (o un stack de Portainer apuntando a este repo, con las variables del `.env`).
4. Crea el registro DNS `drive.tudominio.com` (ver «Subidas grandes» antes de decidir si va con el proxy de Cloudflare).
   Traefik pide el certificado cuando el dominio ya resuelve.
5. Ajustes tras el primer arranque (una sola vez):

```bash
OCC="docker exec -u www-data nextcloud-app php occ"
$OCC config:system:set overwritehost --value=drive.tudominio.com
$OCC config:system:set overwriteprotocol --value=https
$OCC config:system:set trusted_proxies 0 --value=172.16.0.0/12    # la red de Traefik
$OCC app:enable files_external
```

6. Entra en `https://drive.tudominio.com` con `ADMIN_USER` / `ADMIN_PASSWORD` del `.env`.

> **Detalle importante de Traefik:** `nextcloud-app` está en dos redes (`web` e interna). Sin la etiqueta
> `traefik.docker.network=web` (ya incluida en el compose) Traefik puede elegir la IP de la red interna: HTTP responde
> pero **HTTPS se queda colgado**.

## Correo (SMTP)

Crea un buzón solo para el Drive (por ejemplo `drive@tudominio.com`) y configura Nextcloud con
`scripts/configurar-smtp.sh`. Lee la contraseña de una variable de entorno y **silencia la salida de `occ`**, que de
otro modo imprime el valor de la contraseña en pantalla y en los logs.

```bash
SMTP_HOST=mail.tudominio.com SMTP_USER=drive@tudominio.com SMTP_PASSWORD='…' MAIL_DOMAIN=tudominio.com \
  ./scripts/configurar-smtp.sh
```

Con eso funcionan «¿Has olvidado la contraseña?» y los correos de la app de registro.

## Tareas de fondo (cron del sistema)

Por defecto Nextcloud ejecuta sus tareas de fondo («modo AJAX») solo cuando alguien navega por la web. Entre ellas está la
**limpieza de subidas troceadas a medias**: si nunca corre, cada subida fallida deja sus trozos en `data/<usuario>/uploads`
(a mí me acumularon 3,4 GB). Pásalo al cron del sistema:

```bash
$OCC background:cron
sudo install -m 755 scripts/nextcloud-cron /usr/local/sbin/
echo '*/5 * * * * root /usr/local/sbin/nextcloud-cron >/dev/null 2>&1' | sudo tee /etc/cron.d/nextcloud-cron
```

Los registros binarios de MariaDB (`--log-bin`, recomendados por Nextcloud) **no caducan por defecto en 11.4**: el compose
fija `--binlog-expire-logs-seconds=86400`. La alta disponibilidad de este repo va por volcado, no por binlog.

## Registro con aprobación y dominios permitidos

Instala la app **registration** y limita los dominios. La comparación es por **igualdad exacta** del dominio del
correo, así que `@fakeweb82.es` o `@web82.es.otro.com` **no** pasan al permitir `web82.es`.

```bash
$OCC app:install registration
$OCC config:app:set registration allowed_domains --value="tudominio.com;gmail.com"   # separador ;
$OCC config:app:set registration domains_is_blocklist --value=no
$OCC config:app:set registration admin_approval_required --value=yes                 # te llega un correo para aceptar
$OCC group:add amigos
$OCC config:app:set registration registered_user_group --value=amigos
```

El usuario debe verificar su correo y, después, el administrador lo aprueba. La página de alta es `/apps/registration/`.
El correo de los avisos va al correo del usuario administrador: ponle el tuyo (`occ user:setting <admin> settings email …`).

## Archivos de otro servidor por NFS (sin copiarlos)

En el servidor de archivos (`docs/nfs-exports.example`), exporta las carpetas solo a las IP de tus servidores:

```
/mnt/Server_backup  192.168.1.130(rw,sync,all_squash,anonuid=1000,anongid=1000,no_subtree_check)
```

`all_squash` guarda toda escritura remota como un usuario normal (nada de root remoto). En el servidor del Drive,
móntalo en `/etc/fstab` con `soft,nofail,_netdev` para que, si el servidor de archivos cae, no se cuelgue el sistema:

```
192.168.1.131:/mnt/Server_backup  /mnt/nfs-server_backup  nfs  rw,soft,timeo=30,retrans=3,_netdev,nofail  0  0
```

El compose monta ese directorio dentro del contenedor y lo añades como almacenamiento externo de tipo *Local*:

```bash
$OCC files_external:create "Server_backup" local null::null -c datadir=/mnt/server_backup
$OCC files_external:applicable --add-user=admin 1     # solo el admin: son carpetas importantes
```

Con `soft`, si el servidor de archivos está apagado esas carpetas no se ven, pero Nextcloud sigue funcionando.

### Una carpeta por amigo

Un segundo almacenamiento externo con la variable `$user` da a cada usuario del grupo `amigos` su propia carpeta:

```bash
$OCC files_external:create "Mis archivos" local null::null -c 'datadir=/mnt/server_backup/usuarios/$user'
$OCC files_external:applicable --add-group=amigos 3
```

Nextcloud no crea el directorio si no existe, así que `scripts/nextcloud-mkuserdirs` (cron cada 5 min) lo crea para cada
miembro de `amigos`, y `scripts/nextcloud-scan-amigos` (cron cada 5 min) reescanea **solo esas carpetas** (la de cada amigo
y `Server_backup/usuarios` del admin) para que lo que sube uno aparezca en la vista del otro. No reescanees todo el
almacenamiento del admin: con cientos de GB por NFS tarda decenas de minutos y llena la base de datos.

## Subidas grandes (vídeos de cámara, carpetas enormes)

- **Cloudflare gratuito corta a 100 MB por fichero.** Para subir vídeos, el registro DNS del Drive debe ir **sin proxy**
  (nube gris). Si lo haces, mantén esa IP al día con un cliente DDNS (por ejemplo ddclient), porque ya no la oculta Cloudflare.
- Traefik: `respondingTimeouts.readTimeout` alto en el entrypoint `websecure` (aquí 3600 s), o corta las subidas lentas.
- **Límite de peticiones de Traefik:** el navegador sube carpetas con muchísimas peticiones a la vez. Con un `rateLimit`
  o `inFlightReq` global estrecho (100/s, 100 simultáneas) obtendrás **HTTP 429**. Con ráfaga 600 y 250 simultáneas
  funciona y sigue frenando floods reales.
- PHP: el compose fija `PHP_UPLOAD_LIMIT=10G` y `PHP_MEMORY_LIMIT=1G`.
- Para carpetas gigantes, el cliente de escritorio de Nextcloud o WebDAV suben de forma más ordenada que el navegador.

## Alta disponibilidad (opcional)

La base de datos **no se replica en crudo** (copiar los ficheros de MariaDB en caliente puede corromperlos). Se hace por volcado:

1. `scripts/nextcloud-db-dump` (cron cada 30 min en el servidor principal) escribe `${NEXTCLOUD_DIR}/db-dump.sql.gz`.
2. Tu sistema de réplica copia `${NEXTCLOUD_DIR}` al servidor de reserva **excluyendo `db/` y `.env`**.
3. Al tomar el relevo, `scripts/nextcloud-ha-db` arranca solo MariaDB, importa el volcado y después se levanta el resto del stack.

El servidor de reserva monta el mismo NFS, así que ve exactamente los mismos archivos.

## Seguridad

- `.env` nunca va al repositorio. Las carpetas `html/`, `db/` y `data/` tampoco.
- El almacenamiento externo con carpetas importantes, solo para el admin; los amigos, solo su carpeta.
- Con registro abierto, usa siempre dominios permitidos + aprobación del administrador.
- `occ config:system:set … --value=<secreto>` **imprime el secreto**: redirige su salida a `/dev/null`.

## Licencia

MIT.

## Más repos de la familia OpsDocker

- [BlackOpsDocker](https://github.com/Anthonyx82/BlackOpsDocker): proxy inverso Traefik y monitorización.
- [MineOpsDocker](https://github.com/Anthonyx82/MineOpsDocker): Minecraft con Velocity, Pterodactyl y Dynmap.
- [CloudOpsDocker](https://github.com/Anthonyx82/CloudOpsDocker): tu propio «Google Drive» con Nextcloud.
- [MailOpsDocker](https://github.com/Anthonyx82/MailOpsDocker): servidor de correo con docker-mailserver.
- [VoidOpsDocker](https://github.com/Anthonyx82/VoidOpsDocker): bloqueo de anuncios en toda la red con AdGuard Home.
