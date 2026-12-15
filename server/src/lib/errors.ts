/** Error esperado de la API: se responde con `{ error: { code, message } }`. */
export class ErrorApi extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
    message: string,
  ) {
    super(message);
  }
}

export const noAutorizado = () => new ErrorApi(401, "unauthorized", "Sesión no válida. Vuelve a iniciar sesión.");
export const prohibido = () => new ErrorApi(403, "forbidden", "No tienes permiso para hacer esto.");
export const peticionNoValida = (mensaje = "Petición no válida.") => new ErrorApi(400, "bad_request", mensaje);
