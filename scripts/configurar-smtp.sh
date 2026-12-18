#!/bin/bash
# scripts/configurar-smtp.sh — configura el correo saliente de Nextcloud (SMTP con STARTTLS en el 587).
# La contraseña se lee de SMTP_PASSWORD y NO se imprime: `occ config:system:set` hace eco del valor, así que
# su salida se descarta.
#
#   SMTP_HOST=mail.tudominio.com SMTP_USER=drive@tudominio.com SMTP_PASSWORD='…' MAIL_DOMAIN=tudominio.com \
#     ./scripts/configurar-smtp.sh
set -eu
: "${SMTP_HOST:?falta SMTP_HOST}" "${SMTP_USER:?falta SMTP_USER}" "${SMTP_PASSWORD:?falta SMTP_PASSWORD}" "${MAIL_DOMAIN:?falta MAIL_DOMAIN}"
SMTP_PORT="${SMTP_PORT:-587}"
SMTP_SECURE="${SMTP_SECURE:-tls}"          # tls = STARTTLS (587). Para el 465 (SSL implícito): ssl
CONTAINER="${CONTAINER:-nextcloud-app}"
FROM_LOCAL="${FROM_LOCAL:-${SMTP_USER%@*}}"   # la parte antes de la @ del remitente

occ() { docker exec -u www-data "$CONTAINER" php occ "$@"; }

occ config:system:set mail_smtpmode      --value=smtp              >/dev/null
occ config:system:set mail_sendmailmode  --value=smtp              >/dev/null
occ config:system:set mail_smtphost      --value="$SMTP_HOST"      >/dev/null
occ config:system:set mail_smtpport      --value="$SMTP_PORT"      >/dev/null
occ config:system:set mail_smtpsecure    --value="$SMTP_SECURE"    >/dev/null
occ config:system:set mail_smtpauth      --value=1 --type=integer  >/dev/null
occ config:system:set mail_smtpname      --value="$SMTP_USER"      >/dev/null
occ config:system:set mail_smtppassword  --value="$SMTP_PASSWORD"  >/dev/null   # ¡sin eco!
occ config:system:set mail_from_address  --value="$FROM_LOCAL"     >/dev/null
occ config:system:set mail_domain        --value="$MAIL_DOMAIN"    >/dev/null

echo "SMTP configurado: $SMTP_USER@… -> $SMTP_HOST:$SMTP_PORT ($SMTP_SECURE). Prueba «¿Has olvidado la contraseña?» en el login."
