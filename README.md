# Cargar Archivos (Load Files)

Sistema para subir archivos grandes (hasta 500 MB) a un servidor SFTP de forma segura,
con barras de progreso en tiempo real y notificaciones de resultado.

---

## Tecnologias Usadas

| Tecnologia | Para que sirve |
|---|---|
| **FastAPI** (Python) | Servidor web que recibe los archivos |
| **Uvicorn** | Programa que ejecuta el servidor web |
| **Paramiko** | Conexion segura al servidor SFTP |
| **Celery** | Encargado de hacer las subidas en segundo plano |
| **Redis** | Almacena las colas de trabajo y el progreso |
| **Keycloak** | Sistema de inicio de sesion y permisos |
| **Docker** | Contenedores para Redis y SFTP |
| **HTML / CSS / JS** | Pantalla que ve el usuario en el navegador |

---

## Requisitos

- Python 3.12 o superior
- Docker instalado y funcionando
- Navegador web (Chrome, Firefox, Edge)
- Acceso a internet (para Keycloak)

---

## Paso 1: Iniciar los servicios necesarios

### Redis (cola de trabajo)

Una sola vez, ejecutar desde la carpeta `load_files`:

```bash
docker compose up -d
```

Esto inicia Redis, que es el "buzon" donde se guardan los trabajos pendientes
y el progreso de cada subida.

### SFTP (servidor de archivos)

El SFTP debe estar corriendo en `localhost:4223`. Si no lo tienes, debe iniciarse
como contenedor Docker:

```bash
docker run -d \
  --name sftp_local \
  -p 4223:22 \
  -v sftp_data:/home/sftpuser/upload \
  atmoz/sftp:latest \
  sftpuser:Bogota2026!:::upload
```

### Keycloak (inicio de sesion)

Keycloak debe estar corriendo en `http://localhost:8080` con el realm `muhoco`
y el cliente `api-load-files`. Si ya esta configurado de antes, solo verifica
que este funcionando.

---

## Paso 2: Configurar el archivo .env

El archivo `.env` ya viene con valores por defecto. Verifica que tenga estos datos:

```env
SFTP_HOST=127.0.0.1
SFTP_PORT=4223
SFTP_USER=sftpuser
SFTP_PASS=Bogota2026!
SFTP_UPLOAD_DIR=/upload

ALLOWED_FILE_TYPES=REPOSITORIO,FACTURAS,INFORMES
MAX_UPLOAD_SIZE_MB=500

REDIS_URL=redis://localhost:6379/0
TEMP_UPLOAD_DIR=/dev/shm/load_files_uploads

KEYCLOAK_URL=http://localhost:8080
KEYCLOAK_REALM=muhoco
KEYCLOAK_CLIENT_ID=api-load-files
```

Si algo cambia (como la contrasena del SFTP), ajustalo aqui.

---

## Paso 3: Iniciar el sistema

Abre **dos ventanas de terminal** en la carpeta `load_files`.

### Terminal 1: Servidor web (API)

```bash
# Crear carpeta temporal en memoria RAM
mkdir -p /dev/shm/load_files_uploads

# Iniciar el servidor
uvicorn load_files.api.main:app --host 0.0.0.0 --port 8001
```

Dejala corriendo. Veras mensajes como `Starting Load Files Service v1.0.0`.

### Terminal 2: Trabajador de subidas (Worker)

```bash
celery -A load_files.celery_app worker -l info -c 1
```

Este programa se encarga de recibir los archivos y subirlos al SFTP en segundo plano.
Dejala corriendo tambien.

---

## Paso 4: Usar el sistema

1. Abre el navegador en **http://localhost:8001**
2. Inicia sesion con tu usuario y contrasena de Keycloak
   - Ejemplo: usuario `admin-nian`, contrasena `admin8203`
3. Si tienes el rol `load_files.upload`, veras el formulario de subida
4. Selecciona:
   - **Tipo de Archivo**: REPOSITORIO, FACTURAS o INFORMES
   - **Fecha**: la fecha del archivo
   - **Archivo**: el archivo a subir (hasta 500 MB)
5. Haz clic en **Subir Archivo**

### Que veras en pantalla

1. **Barra azul**: "Enviando archivo al servidor..." — el archivo se esta subiendo
2. **Barra amarilla**: "Subiendo a SFTP..." — el servidor esta guardando el archivo
3. **Verde**: "Completado" con todos los detalles del archivo subido

Si algo sale mal, veras una pantalla roja con el mensaje de error.

---

## Como funciona el flujo (explicacion simple)

```
Tu navegador
    ↓ (1) Subes el archivo
Servidor web (FastAPI)
    ↓ (2) Guarda el archivo temporalmente
    ↓ (3) Anota el trabajo en la cola (Redis)
    ↓ (4) Te responde "trabajo recibido" inmediatamente
Tu navegador conecta por WebSocket
    ↓ (5) Se conecta a un canal de progreso
Trabajador (Celery Worker)
    ↓ (6) Toma el archivo de la cola
    ↓ (7) Lo sube al SFTP en pedazos de 4 MB
    ↓ (8) Por cada pedazo, avisa el progreso
Redis (PubSub)
    ↓ (9) Envia el progreso al navegador
Tu navegador
    ↓ (10) Actualiza la barra de progreso en vivo
    ↓ (11) Cuando termina, muestra el resultado
SFTP
    ↓ Archivo guardado en /upload/TIPO/FECHA/archivo
```

### Por que es tan rapido?

- **Subida en segundo plano**: Apenas terminas de subir el archivo, el servidor
  te responde y el trabajo sigue solo.
- **Memoria RAM**: Los archivos temporales se guardan en RAM, no en disco.
- **Ventana grande**: Las conexiones SFTP estan configuradas para enviar mucha
  informacion de una sola vez.
- **Pedazos de 4 MB**: En lugar de enviar el archivo completo de un solo, lo
  parte en pedazos de 4 MB y los envia uno tras otro sin esperar.

---

## Comandos utiles

### Ver si todo esta corriendo

```bash
# Ver Redis
docker ps | grep redis

# Ver SFTP
docker ps | grep sftp

# Ver API (debe mostrar un numero de proceso)
pgrep -f "uvicorn.*load_files"

# Ver Worker
pgrep -f "celery.*load_files"
```

### Detener todo

```bash
# Detener API y Worker
pkill -f "uvicorn.*load_files"
pkill -f "celery.*load_files"

# Detener Redis (sin borrar datos)
docker compose down

# Detener SFTP (sin borrar datos)
docker stop sftp_local
```

### Ver registros (logs)

```bash
# Ver lo que hace la API
tail -f /tmp/api.log        # si redirigiste la salida
# o directamente en la terminal donde corre

# Ver lo que hace el Worker
tail -f /tmp/worker.log
```

---

## Solucion de problemas

| Problema | Solucion |
|---|---|
| "Error de conexion" al subir | Redis no esta corriendo → `docker compose up -d` |
| "SFTP connection error" | SFTP no esta corriendo → verifica con `docker ps` |
| "Token invalido" | Sesion expirada → cierra sesion y vuelve a entrar |
| "Sin Permisos" | El usuario no tiene el rol `load_files.upload` |
| Subida muy lenta | Revisa que el Worker este corriendo (`celery` en terminal 2) |
| Error 503 | Redis caido o cola llena → `docker compose restart` |

---

## Notas importantes

- Los archivos temporales se borran automaticamente despues de subirlos.
- El sistema soporta archivos de hasta **500 MB** por defecto.
- Para cambiar el limite, edita `MAX_UPLOAD_SIZE_MB` en el archivo `.env`.
- La barra de progreso muestra el avance de la subida al SFTP en tiempo real.
- Todo viaja encriptado: la conexion web (Keycloak JWT) y la subida al SFTP (SSH).
