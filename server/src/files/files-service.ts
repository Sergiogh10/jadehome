import { mkdir, readFile, unlink, writeFile } from "node:fs/promises";
import { dirname, join } from "node:path";
import type { Db, Viewer } from "../db/types.js";
import { ErrorApi, prohibido } from "../lib/errors.js";
import { crearRepoArchivos } from "../repos/files-repo.js";

export const MAX_BYTES_FOTO = 8 * 1024 * 1024;

const esJpeg = (b: Buffer): boolean => b.length > 3 && b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff;

export function crearServicioArchivos({ db, directorio }: { db: Db; directorio: string | undefined }) {
  const repo = crearRepoArchivos(db);
  const raiz = (): string => {
    if (!directorio) throw new ErrorApi(503, "files_unavailable", "El servidor no tiene dónde guardar archivos.");
    return directorio;
  };

  return {
    /** Guarda una foto familiar. Repetir la subida del mismo id por su dueño no hace nada. `id` ya viene validado como UUID. */
    async subir(v: Viewer, id: string, contenido: Buffer): Promise<void> {
      if (!esJpeg(contenido)) throw new ErrorApi(400, "bad_file", "Solo se admiten fotos JPEG.");
      const previo = await repo.visible(v, id);
      if (previo?.ownerId === v.userId) return;
      if (previo || (await repo.existe(id))) throw prohibido();
      const ahora = new Date();
      const clave = `${ahora.getUTCFullYear()}/${String(ahora.getUTCMonth() + 1).padStart(2, "0")}/${id.toLowerCase()}`;
      const ruta = join(raiz(), clave);
      await mkdir(dirname(ruta), { recursive: true, mode: 0o700 });
      await writeFile(ruta, contenido, { mode: 0o600 });
      try {
        await repo.crear(v, { id, mime: "image/jpeg", sizeBytes: contenido.length, storageKey: clave });
      } catch (e) {
        await unlink(ruta).catch(() => undefined);
        throw e;
      }
    },

    async leer(v: Viewer, id: string): Promise<{ mime: string; contenido: Buffer }> {
      const a = await repo.visible(v, id);
      const noEsta = new ErrorApi(404, "not_found", "No encontrado.");
      if (!a) throw noEsta;
      const contenido = await readFile(join(raiz(), a.storageKey)).catch(() => undefined);
      if (!contenido) throw noEsta;
      return { mime: a.mime, contenido };
    },
  };
}

export type ServicioArchivos = ReturnType<typeof crearServicioArchivos>;
