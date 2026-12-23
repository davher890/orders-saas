import type { ContentfulStatusCode } from 'hono/utils/http-status'

/** An error the client is meant to see. Thrown inside a transaction, it also rolls it back. */
export class ApiError extends Error {
  constructor(
    readonly status: ContentfulStatusCode,
    readonly code: string,
    readonly data: Record<string, unknown> = {},
  ) {
    super(code)
  }
}
