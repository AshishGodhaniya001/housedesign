const rateLimitRepo = {
  async consume(client, key, windowMs, max) {
    const result = await client.query(
      `INSERT INTO rate_limit_buckets (bucket_key, window_started_at, request_count, expires_at)
       VALUES ($1, now(), 1, now() + ($2 * interval '1 millisecond'))
       ON CONFLICT (bucket_key) DO UPDATE SET
         window_started_at = CASE
           WHEN rate_limit_buckets.window_started_at <= now() - ($2 * interval '1 millisecond') THEN now()
           ELSE rate_limit_buckets.window_started_at END,
         request_count = CASE
           WHEN rate_limit_buckets.window_started_at <= now() - ($2 * interval '1 millisecond') THEN 1
           ELSE rate_limit_buckets.request_count + 1 END,
         expires_at = CASE
           WHEN rate_limit_buckets.window_started_at <= now() - ($2 * interval '1 millisecond')
             THEN now() + ($2 * interval '1 millisecond')
           ELSE rate_limit_buckets.expires_at END
       RETURNING request_count, window_started_at`,
      [key, windowMs],
    );
    return {
      allowed: result.rows[0].request_count <= max,
      retryAfter: Math.max(1, Math.ceil((new Date(result.rows[0].window_started_at).getTime() + windowMs - Date.now()) / 1000)),
    };
  },
};

module.exports = rateLimitRepo;
