import { DurableObject } from 'cloudflare:workers'
import app from './index'
import { sendMissedAlerts } from './push/alerts'
import { runAlarm, wake } from './push/schedule'

/** One per merchant. It wakes up at the exact time of each alert: see push/alerts.ts. */
export class MerchantAlerts extends DurableObject<Env> {
  async taskOpened(merchantId: string): Promise<void> {
    await wake(this.ctx.storage, merchantId)
  }

  override async alarm(): Promise<void> {
    await runAlarm({ env: this.env, executionCtx: this.ctx, storage: this.ctx.storage })
  }
}

// Apart from the API, which the tests run in Node, without the modules of Cloudflare.
export default {
  fetch: app.fetch,
  scheduled: (_event, env, ctx) => sendMissedAlerts({ env, executionCtx: ctx }),
} satisfies ExportedHandler<Env>
