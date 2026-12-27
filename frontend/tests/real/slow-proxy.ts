// A plain HTTP forward proxy on loopback with added delay and a shared rate per direction, so a
// browser context sees a slow mobile network, its workers' synchronous requests included
// (browser network emulation leaves those out). Measurement only.
import net from 'node:net';

/** `cut` sees every request line: "lost" drops the connection unsent, "unanswered" once the answer starts to arrive. */
export async function slowProxy({ rttMs, downKbps, upKbps, cut }: { rttMs: number; downKbps: number; upKbps: number; cut?: (line: string) => 'lost' | 'unanswered' | undefined }) {
  const lane = (kbps: number) => {
    let free = 0;
    return (bytes: number) => {
      const now = performance.now();
      free = Math.max(free, now) + (bytes * 8) / kbps;
      return free - now + rttMs / 2;
    };
  };
  const down = lane(downKbps), up = lane(upKbps);
  const pipe = (from: net.Socket, to: net.Socket, wait: (bytes: number) => number) => {
    let last = 0;
    // Written in the order they came: two timers may fire a millisecond the wrong way round.
    const pieces: Buffer[] = [];
    from.on('data', (chunk: Buffer) => {
      // Small pieces: a large file must not hold the line for everything else at once.
      for (let i = 0; i < chunk.length; i += 4096) {
        const piece = chunk.subarray(i, i + 4096);
        const at = Math.max(last, performance.now() + wait(piece.length));
        last = at;
        pieces.push(piece);
        setTimeout(() => { const next = pieces.shift()!; if (!to.destroyed) to.write(next); }, at - performance.now());
      }
      from.pause();
      setTimeout(() => from.resume(), Math.max(0, last - performance.now() - rttMs));
    });
    from.on('end', () => setTimeout(() => to.end(), Math.max(0, last - performance.now()) + 5));
    from.on('error', () => to.destroy());
    from.on('close', () => setTimeout(() => to.destroy(), Math.max(0, last - performance.now()) + 50));
  };
  const server = net.createServer((client) => {
    client.once('data', (first) => {
      client.pause();
      const target = /^\S+ http:\/\/([^/:\s]+)(?::(\d+))?/.exec(first.toString('latin1'));
      if (!target) return client.destroy();
      // One extra round trip: opening the connection.
      setTimeout(() => {
        const upstream = net.connect(Number(target[2] ?? 80), target[1] === 'localhost' ? '127.0.0.1' : target[1], () => {
          if (cut) client.on('data', (chunk: Buffer) => {
            const line = /^[A-Z]+ http:\/\/\S+/.exec(chunk.toString('latin1'))?.[0];
            const how = line && cut(line);
            if (how === 'lost') { upstream.destroy(); client.destroy(); }
            else if (how) upstream.prependOnceListener('data', () => { upstream.destroy(); client.destroy(); });
          });
          pipe(client, upstream, up);
          pipe(upstream, client, down);
          client.unshift(first);
          client.resume();
        });
        upstream.on('error', () => client.destroy());
      }, rttMs);
    });
    client.on('error', () => {});
  });
  await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));
  return { url: `http://127.0.0.1:${(server.address() as net.AddressInfo).port}`, close: () => server.close() };
}
