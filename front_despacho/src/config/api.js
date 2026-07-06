// Configuración centralizada de endpoints del backend.
// Los valores se inyectan en build-time (Vite) mediante variables VITE_*.
// Ver .env.example / docker-compose.yml para su definición en cada entorno.
//
// Se usa "??" (nullish coalescing) en vez de "||" a propósito: si la variable
// se define explícitamente como cadena vacía (como en el despliegue en AWS,
// donde el frontend y las APIs quedan detrás del mismo ALB y se usan rutas
// relativas "/api/v1/..."), NO debe caer al valor por defecto de localhost.
// Solo cae al default si la variable no fue definida en absoluto (desarrollo local).

export const API_VENTAS_URL = import.meta.env.VITE_API_VENTAS_URL ?? "http://localhost:8080";
export const API_DESPACHO_URL = import.meta.env.VITE_API_DESPACHO_URL ?? "http://localhost:8081";
