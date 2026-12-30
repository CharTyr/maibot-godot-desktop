import { DatabaseSync } from "node:sqlite";

export interface FakeSqlCursor {
  toArray(): Record<string, unknown>[];
}

export class FakeSqlStorage {
  readonly db: DatabaseSync;
  writeStatements = 0;
  readStatements = 0;
  totalStatements = 0;

  constructor() {
    this.db = new DatabaseSync(":memory:");
  }

  exec(query: string, ...bindings: unknown[]): FakeSqlCursor {
    const trimmed = query.trim();
    const upper = trimmed.toUpperCase();
    const hasMultipleStatements =
      bindings.length === 0 &&
      trimmed.split(";").filter((s) => s.trim().length > 0).length > 1;

    if (hasMultipleStatements) {
      this.db.exec(trimmed);
      return { toArray: () => [] };
    }

    this.totalStatements += 1;
    if (
      upper.startsWith("INSERT") ||
      upper.startsWith("UPDATE") ||
      upper.startsWith("DELETE") ||
      upper.startsWith("REPLACE")
    ) {
      this.writeStatements += 1;
    } else if (upper.startsWith("SELECT") || upper.startsWith("PRAGMA")) {
      this.readStatements += 1;
    }

    const stmt = this.db.prepare(trimmed);
    const params = bindings as Array<string | number | Uint8Array | null>;
    if (upper.startsWith("SELECT") || upper.includes("RETURNING")) {
      const rows = stmt.all(...params) as Record<string, unknown>[];
      return { toArray: () => rows };
    }
    stmt.run(...params);
    return { toArray: () => [] };
  }

  close(): void {
    this.db.close();
  }
}

export class FakeWebSocket {
  readonly sentFrames: string[] = [];
  closed = false;
  closeCode: number | null = null;
  closeReason: string | null = null;
  private attachmentJson: string | null = null;
  maxAttachmentBytes = 0;
  peer: FakeWebSocket | null = null;
  throwOnSerialize = false;
  throwOnSend = false;

  send(data: string | ArrayBuffer | ArrayBufferView): void {
    if (this.closed) {
      throw new Error("Socket is closed");
    }
    if (this.throwOnSend) {
      throw new Error("Simulated WebSocket send failure");
    }
    const text = typeof data === "string" ? data : new TextDecoder().decode(data as ArrayBuffer);
    if (this.peer) {
      this.peer.sentFrames.push(text);
    } else {
      this.sentFrames.push(text);
    }
  }

  close(code = 1000, reason = ""): void {
    if (this.closed) {
      return;
    }
    this.closed = true;
    this.closeCode = code;
    this.closeReason = reason;
    if (this.peer && !this.peer.closed) {
      this.peer.closed = true;
      this.peer.closeCode = code;
      this.peer.closeReason = reason;
    }
  }

  serializeAttachment(value: unknown): void {
    if (this.throwOnSerialize) {
      throw new Error("Socket is half-closed");
    }
    const encoded = JSON.stringify(value);
    const bytes = new TextEncoder().encode(encoded).byteLength;
    if (bytes > 2048) {
      throw new Error(`Attachment exceeds 2048 bytes (${bytes})`);
    }
    if (bytes > this.maxAttachmentBytes) {
      this.maxAttachmentBytes = bytes;
    }
    this.attachmentJson = encoded;
  }

  deserializeAttachment(): unknown {
    if (this.attachmentJson === null) {
      return null;
    }
    return JSON.parse(this.attachmentJson);
  }

  drainJson(): Array<Record<string, unknown>> {
    const out = this.sentFrames.map((f) => JSON.parse(f) as Record<string, unknown>);
    this.sentFrames.length = 0;
    return out;
  }

  drainRaw(): string[] {
    const out = [...this.sentFrames];
    this.sentFrames.length = 0;
    return out;
  }
}

export function createFakeWebSocketPair(): [FakeWebSocket, FakeWebSocket] {
  const client = new FakeWebSocket();
  const server = new FakeWebSocket();
  client.peer = server;
  server.peer = client;
  return [client, server];
}

export class FakeDurableObjectState {
  readonly sql = new FakeSqlStorage();
  readonly sockets: FakeWebSocket[] = [];
  readonly pendingWaitUntils: Promise<unknown>[] = [];
  alarmAtMs: number | null = null;
  autoResponsePair: { request: string; response: string } | null = null;
  onSetAlarm: ((ts: number) => Promise<void> | void) | null = null;

  readonly storage = {
    sql: this.sql,
    transactionSync: <T>(fn: () => T): T => {
      this.sql.db.exec("BEGIN");
      try {
        const result = fn();
        this.sql.db.exec("COMMIT");
        return result;
      } catch (error) {
        this.sql.db.exec("ROLLBACK");
        throw error;
      }
    },
    setAlarm: async (ts: number | Date): Promise<void> => {
      const ms = typeof ts === "number" ? ts : ts.getTime();
      this.alarmAtMs = ms;
      if (this.onSetAlarm) {
        await this.onSetAlarm(ms);
      }
    },
    getAlarm: async (): Promise<number | null> => this.alarmAtMs,
    deleteAlarm: async (): Promise<void> => {
      this.alarmAtMs = null;
    },
  };

  acceptWebSocket(ws: WebSocket): void {
    this.sockets.push(ws as unknown as FakeWebSocket);
  }

  getWebSockets(): WebSocket[] {
    return this.sockets.filter((s) => !s.closed) as unknown as WebSocket[];
  }

  setWebSocketAutoResponse(pair: WebSocketRequestResponsePair): void {
    this.autoResponsePair = {
      request: (pair as unknown as { request: string }).request,
      response: (pair as unknown as { response: string }).response,
    };
  }

  waitUntil(promise: Promise<unknown>): void {
    this.pendingWaitUntils.push(promise);
  }

  async flushWaitUntil(): Promise<void> {
    while (this.pendingWaitUntils.length > 0) {
      const batch = this.pendingWaitUntils.splice(0, this.pendingWaitUntils.length);
      await Promise.allSettled(batch);
    }
  }

  asDurableObjectState(): DurableObjectState {
    return this as unknown as DurableObjectState;
  }
}

export function createFakeNamespace(
  resolveTarget: (name: string) => { fetch(request: Request): Promise<Response> },
): DurableObjectNamespace {
  return {
    idFromName(name: string) {
      return { name, toString: () => name } as unknown as DurableObjectId;
    },
    get(id: DurableObjectId) {
      const name = String(id);
      const target = resolveTarget(name);
      return {
        fetch(input: RequestInfo | URL, init?: RequestInit): Promise<Response> {
          const req = input instanceof Request ? input : new Request(String(input), init);
          return target.fetch(req);
        },
      } as unknown as DurableObjectStub;
    },
  } as unknown as DurableObjectNamespace;
}
