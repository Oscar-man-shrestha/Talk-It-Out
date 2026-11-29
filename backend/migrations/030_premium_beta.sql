-- 030_premium_beta.sql: free beta Premium (API.md 76).
-- Until payments can be taken, a user can turn on Premium for free once,
-- for PREMIUM_BETA_DAYS. It is stored like any subscription, with the
-- provider 'beta' and status 'cancelled' (it does not renew; access lasts
-- until expires_at). A paid subscription later simply takes over.
ALTER TABLE subscriptions DROP CONSTRAINT subscriptions_provider_check;
ALTER TABLE subscriptions ADD CONSTRAINT subscriptions_provider_check
  CHECK (provider IN ('manual', 'revenuecat', 'razorpay', 'beta'));
