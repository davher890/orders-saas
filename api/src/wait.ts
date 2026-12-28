/** On its own so that the tests do not have to wait. */
export const wait = (ms: number) => new Promise<void>((resolve) => setTimeout(resolve, ms))
