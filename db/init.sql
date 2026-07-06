-- Se ejecuta automáticamente la primera vez que se levanta el contenedor de MySQL.
-- Crea una base de datos independiente para cada microservicio (buena práctica:
-- aislamiento de datos por servicio) y otorga permisos al usuario de la aplicación.

CREATE DATABASE IF NOT EXISTS ventas_db CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE DATABASE IF NOT EXISTS despachos_db CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- NOTA: el usuario "app_user" ya fue creado por la imagen oficial de MySQL usando
-- las variables MYSQL_USER / MYSQL_PASSWORD definidas en docker-compose.yml / .env.
-- Debe coincidir con DB_USERNAME usado por los backends.
GRANT ALL PRIVILEGES ON ventas_db.* TO 'app_user'@'%';
GRANT ALL PRIVILEGES ON despachos_db.* TO 'app_user'@'%';
FLUSH PRIVILEGES;
