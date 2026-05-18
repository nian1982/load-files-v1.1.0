# Guia de Despliegue en Produccion

## Load Files Service

---

## Requisitos del servidor

- **Sistema operativo:** Ubuntu 22.04 / 24.04 o Debian 12
- **Python:** 3.12 o superior
- **Docker:** Para Redis y SFTP (opcional si ya tienes estos servicios)
- **Nginx:** Para terminar SSL/TLS y servir como proxy reverso
- **Acceso root** o sudo para instalar servicios

---

## 1. Requisitos del sistema

```bash
# Actualizar paquetes
sudo apt update && sudo apt upgrade -y

# Instalar Python y herramientas
sudo apt install -y python3 python3-pip python3-venv

# Instalar Nginx
sudo apt install -y nginx

# Verificar instalacion
python3 --version   # Debe ser 3.12+
nginx -v
```

---

## 2. Clonar / Copiar la aplicacion

```bash
# Crear directorio para la aplicacion
sudo mkdir -p /opt/load-files
sudo chown $USER:$USER /opt/load-files

# Copiar los archivos (desde tu maquina local al servidor)
# Opcion A: si tienes el codigo en el servidor via git
git clone <tu-repositorio> /opt/load-files

# Opcion B: copiar via SCP desde tu maquina local
# scp -r ./load_files usuario@servidor:/opt/load-files/

# Crear entorno virtual de Python
cd /opt/load-files
python3 -m venv venv
source venv/bin/activate
pip install -r requirements.txt
```

---

## 3. Configurar variables de entorno

Crear el archivo `/opt/load-files/load_files/.env`:

```env
# ── Entorno ───────────────────────────────────────────────────
APP_NAME=Load Files Service
APP_VERSION=1.0.0
ENVIRONMENT=production

# ── SFTP ──────────────────────────────────────────────────────
SFTP_HOST=192.168.1.100        # IP del servidor SFTP
SFTP_PORT=22
SFTP_USER=usuario_sftp
SFTP_PASS=contraseña_segura
SFTP_UPLOAD_DIR=/upload

# ── Archivos permitidos ──────────────────────────────────────
ALLOWED_FILE_TYPES=REPOSITORIO,FACTURAS,INFORMES
ALLOWED_EXTENSIONS=.xlsx,.xls,.csv,.pdf
MAX_UPLOAD_SIZE_MB=500

# ── Keycloak ──────────────────────────────────────────────────
KEYCLOAK_URL=https://keycloak.tudominio.com
KEYCLOAK_REALM=muhoco
KEYCLOAK_CLIENT_ID=api-load-files
KEYCLOAK_VERIFY_AUDIENCE=false

# ── Redis ─────────────────────────────────────────────────────
REDIS_URL=redis://:contraseña@127.0.0.1:6379/0
TEMP_UPLOAD_DIR=/dev/shm/load_files_uploads
SFTP_CHUNK_SIZE=4194304
```

**Nota:** `ENVIRONMENT=production` activa automaticamente:
- Logs en nivel WARNING (no DEBUG)
- Errores genericos al usuario (no detalles internos)
- Se puede sobrescribir con `LOG_LEVEL_OVERRIDE=DEBUG` para depuracion temporal

---

## 4. Iniciar Redis

Si usas Docker:

```bash
docker run -d \
  --name redis \
  --restart unless-stopped \
  -p 127.0.0.1:6379:6379 \
  redis:7-alpine \
  redis-server --requirepass "contraseña_segura"
```

O desde el repositorio:

```bash
cd /opt/load-files
docker compose up -d
```

---

## 5. Iniciar la API

Crear un servicio systemd para que la API arranque automaticamente.

Archivo `/etc/systemd/system/load-files-api.service`:

```ini
[Unit]
Description=Load Files API
After=network.target redis.service

[Service]
Type=simple
User=www-data
Group=www-data
WorkingDirectory=/opt/load-files
Environment=PATH=/opt/load-files/venv/bin:/usr/bin
ExecStart=/opt/load-files/venv/bin/uvicorn \
    load_files.api.main:app \
    --host 127.0.0.1 \
    --port 8001 \
    --workers 2 \
    --timeout-keep-alive 120
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
```

Activar e iniciar:

```bash
sudo systemctl daemon-reload
sudo systemctl enable load-files-api
sudo systemctl start load-files-api
sudo systemctl status load-files-api  # Verificar que esta corriendo
```

---

## 6. Iniciar el Worker

Crear servicio systemd para el worker de Celery.

Archivo `/etc/systemd/system/load-files-worker.service`:

```ini
[Unit]
Description=Load Files Celery Worker
After=network.target redis.service load-files-api.service

[Service]
Type=simple
User=www-data
Group=www-data
WorkingDirectory=/opt/load-files
Environment=PATH=/opt/load-files/venv/bin:/usr/bin
ExecStart=/opt/load-files/venv/bin/celery \
    -A load_files.celery_app \
    worker \
    -l info \
    -c 2 \
    --max-tasks-per-child 10
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
```

Activar e iniciar:

```bash
sudo systemctl daemon-reload
sudo systemctl enable load-files-worker
sudo systemctl start load-files-worker
sudo systemctl status load-files-worker
```

---

## 7. Configurar Nginx

```bash
# Copiar la plantilla de nginx
sudo cp /opt/load-files/load_files/nginx.conf /etc/nginx/sites-available/load-files.conf

# Editar y ajustar dominio y rutas de certificados
sudo nano /etc/nginx/sites-available/load-files.conf
```

Ajustar:
- `server_name`: tu-dominio.com → el dominio real
- `ssl_certificate` y `ssl_certificate_key`: rutas a tus certificados SSL
- `client_max_body_size`: igual que `MAX_UPLOAD_SIZE_MB` en el `.env`

Activar y recargar:

```bash
sudo ln -s /etc/nginx/sites-available/load-files.conf /etc/nginx/sites-enabled/
sudo nginx -t                    # Probar configuracion
sudo systemctl reload nginx      # Recargar sin cortar conexiones
```

---

## 8. Configurar SSL (SSL)

### Opcion A: Certificado existente (empresarial)

Ya tienes los certificados, solo ajusta las rutas en `nginx.conf`:
```nginx
ssl_certificate     /etc/ssl/certs/tu-certificado.pem;
ssl_certificate_key /etc/ssl/private/tu-certificado.key;
```

### Opcion B: Let's Encrypt (gratuito, auto-renovable)

```bash
# Instalar Certbot
sudo apt install -y certbot python3-certbot-nginx

# Obtener certificado (esto configura nginx automaticamente)
sudo certbot --nginx -d tu-dominio.com

# Verificar renovacion automatica
sudo certbot renew --dry-run
```

---

## 9. Verificar que todo funciona

```bash
# 1. Redis responde
redis-cli -a "contraseña" ping
# Debe responder: PONG

# 2. API responde
curl -s http://127.0.0.1:8001/health | python3 -m json.tool
# Debe mostrar: {"status": "healthy", "redis": "ok", ...}

# 3. Nginx responde con HTTPS
curl -sI https://tu-dominio.com
# Debe responder: 200 OK

# 4. Ver logs de servicios
sudo journalctl -u load-files-api -n 20 --no-pager
sudo journalctl -u load-files-worker -n 20 --no-pager
```

---

## 10. Monitoreo de logs

```bash
# Ver logs en tiempo real
sudo journalctl -u load-files-api -f
sudo journalctl -u load-files-worker -f

# Logs de Nginx
sudo tail -f /var/log/nginx/load-files-access.log
sudo tail -f /var/log/nginx/load-files-error.log
```

---

## Mantenimiento

### Actualizar la aplicacion

```bash
cd /opt/load-files
git pull                          # o copiar los nuevos archivos
source venv/bin/activate
pip install -r requirements.txt   # nuevas dependencias
sudo systemctl restart load-files-api
sudo systemctl restart load-files-worker
```

### Respaldos

Los archivos estan en el servidor SFTP (no en este servidor). Respaldar:

```bash
# Respaldar configuracion
sudo cp /opt/load-files/load_files/.env /root/backups/.env.$(date +%Y%m%d)

# Respaldar datos de Redis (opcional)
docker exec redis redis-cli -a "contraseña" SAVE
```

### Reiniciar todo

```bash
sudo systemctl restart load-files-api
sudo systemctl restart load-files-worker
sudo systemctl reload nginx
```

### Detener todo

```bash
sudo systemctl stop load-files-worker
sudo systemctl stop load-files-api
sudo systemctl stop nginx
```

---

## Arquitectura

```
Usuario (navegador)
    │
    ▼  HTTPS
Nginx (SSL, limite de subida, proxy)
    │
    ▼  http://127.0.0.1:8001
FastAPI API (autenticacion, validacion)
    │
    ├── Redis (cola de trabajos + progreso)
    │
    ▼
Celery Worker (subida a SFTP con progreso)
    │
    ▼
Servidor SFTP
```

## Puertos usados

| Puerto | Servicio | Acceso |
|---|---|---|
| 443 | Nginx HTTPS | Publico |
| 80 | Nginx HTTP (redirige a HTTPS) | Publico |
| 8001 | FastAPI API | Solo localhost |
| 6379 | Redis | Solo localhost |
| 22 | SFTP | Red interna |
