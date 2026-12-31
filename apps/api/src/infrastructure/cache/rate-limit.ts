import { createHash } from 'node:crypto';

import { createRedisClient } from './redis';

export type RateLimit = { name: string; subject: string; limit: number; windowSeconds: number };

/**
 * Counts one attempt against each limit. Returns the seconds to wait when a
 * limit is exceeded, otherwise null. Subjects are hashed so Redis holds no email
 * or IP address. A Redis outage allows the request rather than blocking sign-in.
 */
export async function consumeRateLimits(limits: RateLimit[]): Promise<number | null> {
  try {
    const redis = createRedisClient();
    const keys = limits.map(({ name, subject }) =>
      `rate:${name}:${createHash('sha256').update(subject).digest('hex')}`);
    const pipeline = redis.pipeline();
    limits.forEach(({ windowSeconds }, index) => {
      // Creating the key with its expiry first means a counter can never lack one.
      pipeline.set(keys[index], 0, { ex: windowSeconds, nx: true });
      pipeline.incr(keys[index]);
    });
    const results = await pipeline.exec<unknown[]>();
    const exceeded = limits.filter(({ limit }, index) => Number(results[index * 2 + 1]) > limit);
    return exceeded.length ? Math.max(...exceeded.map(({ windowSeconds }) => windowSeconds)) : null;
  } catch (error) {
    console.error('rate limit check failed', error instanceof Error ? error.name : 'unknown');
    return null;
  }
}
