// Which tiles the engine holds, read from the WorldLink stream's headers as it passes (type byte, u32 length, and a
// tile's key: level u8, x i32, y i32), without buffering the meshes.
export class TileKeys {
  constructor() { this.keys = new Map(); this.head = []; this.skip = 0; }

  push(chunk) {
    let i = 0;
    while (i < chunk.length) {
      if (this.skip > 0) {
        const n = Math.min(this.skip, chunk.length - i);
        this.skip -= n;
        i += n;
        continue;
      }
      this.head.push(chunk[i++]);
      const h = this.head;
      if (h.length === 5) {
        this.kind = h[0];
        this.length = (h[1] | (h[2] << 8) | (h[3] << 16) | (h[4] << 24)) >>> 0;
        if (this.kind !== 3 && this.kind !== 4) { this.skip = this.length; this.head = []; }
      } else if (h.length === 14) {
        const view = new DataView(new Uint8Array(h).buffer);
        const key = [h[5], view.getInt32(6, true), view.getInt32(10, true)];
        if (this.kind === 3) this.keys.set(key.join(","), key); else this.keys.delete(key.join(","));
        this.skip = this.length - 9;
        this.head = [];
      }
    }
  }

  list() { return [...this.keys.values()]; }
  get size() { return this.keys.size; }
}
