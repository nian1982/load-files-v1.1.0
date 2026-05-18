#!/bin/bash
# Configura Keycloak para la API load_files
# Crea el cliente api-load-files y los roles necesarios

KEYCLOAK_URL="http://localhost:8080"
REALM="muhoco"
ADMIN_USER="nian-admin"
ADMIN_PASSWORD="admin8203"
CLIENT_ID="api-load-files"

echo "=== Configuracion de Keycloak para $CLIENT_ID ==="

# Obtener token de admin
echo "Obteniendo token de admin..."
TOKEN=$(curl -s -X POST "$KEYCLOAK_URL/realms/master/protocol/openid-connect/token" \
  -H "Content-Type: application/x-www-form-urlencoded" \
  -d "client_id=admin-cli" \
  -d "username=$ADMIN_USER" \
  -d "password=$ADMIN_PASSWORD" \
  -d "grant_type=password" | jq -r '.access_token')

if [ -z "$TOKEN" ] || [ "$TOKEN" = "null" ]; then
    echo "Error: No se pudo obtener token de admin. Verifique credenciales."
    exit 1
fi
echo "Token obtenido correctamente."

# Crear cliente
echo "Creando cliente $CLIENT_ID..."
CLIENT_REP=$(cat <<EOF
{
  "clientId": "$CLIENT_ID",
  "name": "API Load Files",
  "description": "Cliente para la API de carga de archivos a SFTP",
  "protocol": "openid-connect",
  "publicClient": true,
  "standardFlowEnabled": false,
  "directAccessGrantsEnabled": true,
  "serviceAccountsEnabled": false,
  "implicitFlowEnabled": false,
  "authorizationServicesEnabled": false
}
EOF
)

RESP=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$KEYCLOAK_URL/admin/realms/$REALM/clients" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d "$CLIENT_REP")

if [ "$RESP" = "201" ]; then
    echo "Cliente creado exitosamente."
elif [ "$RESP" = "409" ]; then
    echo "El cliente ya existe. Continuando..."
else
    echo "Error creando cliente. HTTP $RESP"
fi

# Obtener ID del cliente
CLIENT_UUID=$(curl -s "$KEYCLOAK_URL/admin/realms/$REALM/clients" \
  -H "Authorization: Bearer $TOKEN" \
  | jq -r ".[] | select(.clientId==\"$CLIENT_ID\") | .id")

echo "Client UUID: $CLIENT_UUID"

# Crear roles para el cliente
echo "Creando roles..."
for ROLE in "load_files.upload"; do
    ROLE_REP=$(cat <<EOF
{
  "name": "$ROLE",
  "description": "Rol $ROLE para $CLIENT_ID",
  "clientRole": true
}
EOF
)
    RESP=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$KEYCLOAK_URL/admin/realms/$REALM/clients/$CLIENT_UUID/roles" \
      -H "Authorization: Bearer $TOKEN" \
      -H "Content-Type: application/json" \
      -d "$ROLE_REP")

    if [ "$RESP" = "201" ]; then
        echo "  Rol '$ROLE' creado."
    elif [ "$RESP" = "409" ]; then
        echo "  Rol '$ROLE' ya existe."
    else
        echo "  Error creando rol '$ROLE'. HTTP $RESP"
    fi
done

# Asignar roles a usuarios
echo ""
echo "Asignando roles a usuarios..."
for USER in "nian" "nelson"; do
    USER_ID=$(curl -s "$KEYCLOAK_URL/admin/realms/$REALM/users?username=$USER" \
      -H "Authorization: Bearer $TOKEN" \
      | jq -r '.[0].id')

    if [ -z "$USER_ID" ] || [ "$USER_ID" = "null" ]; then
        echo "  Usuario '$USER' no encontrado. Omitiendo."
        continue
    fi

    for ROLE in "load_files.upload"; do
        ROLE_REP=$(cat <<EOF
[{
  "id": "$(curl -s "$KEYCLOAK_URL/admin/realms/$REALM/clients/$CLIENT_UUID/roles" \
    -H "Authorization: Bearer $TOKEN" \
    | jq -r ".[] | select(.name==\"$ROLE\") | .id")",
  "name": "$ROLE"
}]
EOF
)
        RESP=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$KEYCLOAK_URL/admin/realms/$REALM/users/$USER_ID/role-mappings/clients/$CLIENT_UUID" \
          -H "Authorization: Bearer $TOKEN" \
          -H "Content-Type: application/json" \
          -d "$ROLE_REP")

        if [ "$RESP" = "204" ]; then
            echo "  Rol '$ROLE' asignado a '$USER'."
        else
            echo "  Error asignando rol '$ROLE' a '$USER'. HTTP $RESP"
        fi
    done
done

# Crear usuario admin-nian si no existe
echo ""
echo "Creando usuario admin-nian..."
ADMIN_NIAN_ID=$(curl -s "$KEYCLOAK_URL/admin/realms/$REALM/users?username=admin-nian" \
  -H "Authorization: Bearer $TOKEN" | jq -r '.[0].id // empty')

if [ -z "$ADMIN_NIAN_ID" ]; then
    RESP=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$KEYCLOAK_URL/admin/realms/$REALM/users" \
      -H "Authorization: Bearer $TOKEN" \
      -H "Content-Type: application/json" \
      -d '{
        "username": "admin-nian",
        "enabled": true,
        "firstName": "Admin",
        "lastName": "Nian",
        "credentials": [{"type": "password", "value": "admin8203", "temporary": false}]
      }')
    if [ "$RESP" = "201" ]; then
        echo "  Usuario 'admin-nian' creado."
        ADMIN_NIAN_ID=$(curl -s "$KEYCLOAK_URL/admin/realms/$REALM/users?username=admin-nian" \
          -H "Authorization: Bearer $TOKEN" | jq -r '.[0].id')
    else
        echo "  Error creando usuario 'admin-nian'. HTTP $RESP"
    fi
else
    echo "  Usuario 'admin-nian' ya existe."
fi

# Asignar rol load_files.upload a admin-nian
if [ -n "$ADMIN_NIAN_ID" ]; then
    ROLE_ID=$(curl -s "$KEYCLOAK_URL/admin/realms/$REALM/clients/$CLIENT_UUID/roles" \
      -H "Authorization: Bearer $TOKEN" \
      | jq -r '.[] | select(.name=="load_files.upload") | .id')
    RESP=$(curl -s -o /dev/null -w "%{http_code}" -X POST \
      "$KEYCLOAK_URL/admin/realms/$REALM/users/$ADMIN_NIAN_ID/role-mappings/clients/$CLIENT_UUID" \
      -H "Authorization: Bearer $TOKEN" \
      -H "Content-Type: application/json" \
      -d "[{\"id\": \"$ROLE_ID\", \"name\": \"load_files.upload\"}]")
    if [ "$RESP" = "204" ]; then
        echo "  Rol 'load_files.upload' asignado a 'admin-nian'."
    else
        echo "  Error asignando rol a 'admin-nian'. HTTP $RESP"
    fi
fi

echo ""
echo "=== Configuracion completada ==="
echo "Cliente: $CLIENT_ID"
echo "Roles: load_files.upload"
echo "Usuarios: nian, nelson, admin-nian"
echo ""
echo "Prueba rapida:"
echo '# Como admin-nian:'
echo 'TOKEN=$(curl -s -X POST '$KEYCLOAK_URL'/realms/'$REALM'/protocol/openid-connect/token \'
echo '  -H "Content-Type: application/x-www-form-urlencoded" \'
echo '  -d "client_id='$CLIENT_ID'" \'
echo '  -d "username=admin-nian" -d "password=admin8203" \'
echo '  -d "grant_type=password" | jq -r '\''.access_token'\'')'
echo ""
echo 'curl -s -X POST http://localhost:8001/upload \'
echo '  -H "Authorization: Bearer $TOKEN" \'
echo '  -F "tipo_archivo=REPOSITORIO" \'
echo '  -F "fecha=2026-05-17" \'
echo '  -F "file=@./archivo.pdf" | jq'
echo ""
echo '# O desde el login endpoint de la API:'
echo 'curl -s -X POST http://localhost:8001/login \'
echo '  -H "Content-Type: application/json" \'
echo '  -d '\''{"username":"admin-nian","password":"admin8203"}'\'' | jq'
