import { createAccountRouter } from './account';
import { Router, RequestHandler } from 'express';
import { Pool } from 'pg';
import { Config } from '../config';
import { RealtimeHub } from '../realtime';
import { createAuthMiddleware } from '../middleware/auth';
import { createAuthRouter, createMeHandler } from './auth';
import { createEventsRouter } from './events';
import { createFeedRouter } from './feed';
import { createFeedDiscoveryRouter } from './feedDiscovery';
import { createPeopleRouter } from './people';
import { createGoogleAuthRouter } from './googleAuth';
import { createGroupsRouter } from './groups';
import { createMessagesRouter } from './messages';
import { createLabsRouter } from './labs';
import { createNotificationsRouter } from './notifications';
import { createPasswordResetRouter } from './passwordReset';
import { createAttachmentsRouter } from './attachments';
import { createSecurityRouter } from './security';
import { createMediaRouter, createProfilesRouter } from './profiles';
import { createNotificationsReadAllRouter, createReactionsRouter } from './reactions';
import { createRefreshRouter } from './refresh';
import '../types';
import { createGroupInvitesRouter, createInvitesRouter } from './invites';
import { createBillingRouter } from './billing';
import { createInsightsRouter } from './insights';
import { createGroupSummaryRouter } from './groupSummary';
import { createInvitationsRouter } from './invitations';
import { createMemberPremiumRouter } from './memberPremium';
import { createAssistRouter } from './assist';
import { createAssistClient } from '../assistClient';
import { createDiscoverRouter } from './discover';

/**
 * The full API router. It is mounted at both / and /api/v1 so the Flutter
 * app works with the default base URL http://localhost:3000 and with the
 * documented http://localhost:3000/api/v1.
 */
export function createApiRouter(
  pool: Pool,
  appConfig: Config,
  opts: { authLimiter?: RequestHandler; realtime?: RealtimeHub } = {},
): Router {
  const router = Router();
  const requireAuth = createAuthMiddleware(pool, appConfig.jwtSecret);

  // Strict per-IP limit on credential endpoints (15-minute window).
  if (opts.authLimiter) {
    router.use(
      [
        '/auth/login',
        '/auth/register',
        '/auth/refresh',
        '/auth/password-reset',
        '/auth/password-reset/confirm',
        '/auth/change-password',
        '/auth/google',
      ],
      opts.authLimiter,
    );
  }

  // Cheap and public; never touches the database.
  router.get('/health', (_req, res) => {
    res.json({ status: 'ok' });
  });

  // Readiness: one trivial query; 503 envelope when the database is down.
  // Reports no internals beyond up/down.
  router.get('/ready', async (_req, res) => {
    try {
      await pool.query('SELECT 1');
      res.json({ status: 'ready' });
    } catch {
      res.status(503).json({
        error: { code: 'not_ready', message: 'The service is not ready.' },
      });
    }
  });

  router.use('/auth', createAuthRouter(pool, appConfig.jwtSecret, requireAuth, appConfig));
  router.get('/me', requireAuth, createMeHandler());
  router.use(
    '/groups',
    createGroupsRouter(pool, requireAuth, appConfig.pipelineMaxInputChars),
  );
  router.use('/messages', createMessagesRouter(pool, requireAuth));
  // Discovery paths first so GET /posts/:postId does not take them.
  // Neural analysis and writing help from the local assist service (Run 156).
  const assistClient = createAssistClient({
    assistUrl: appConfig.assistUrl,
    pipelineApiKey: appConfig.pipelineApiKey,
  });
  router.use('/posts', createFeedDiscoveryRouter(pool, requireAuth, assistClient));
  router.use('/posts', createFeedRouter(pool, requireAuth, assistClient));
  router.use('/notifications', createNotificationsRouter(pool, requireAuth));
  router.use('/labs', createLabsRouter(pool, requireAuth));

  // Additions after the v1 client contract (not yet called by the Flutter
  // app). Mounted after the routers above so they never shadow them.
  router.use('/auth', createRefreshRouter(pool, appConfig.jwtSecret, requireAuth, appConfig));
  router.use('/auth', createPasswordResetRouter(pool, appConfig));
  router.use('/auth', createSecurityRouter(pool, requireAuth, appConfig));
  router.use('/auth', createGoogleAuthRouter(pool, appConfig));
  router.use('/groups', createReactionsRouter(pool, requireAuth));
  router.use('/groups', createAttachmentsRouter(pool, requireAuth));
  router.use('/notifications', createNotificationsReadAllRouter(pool, requireAuth));
  router.use('/groups/:groupId/invites', createGroupInvitesRouter(pool, appConfig, requireAuth));
  router.use('/invites', createInvitesRouter(pool, requireAuth));
  router.use('/invitations', createInvitationsRouter(pool, requireAuth));
  router.use('/groups/:groupId/summary', createGroupSummaryRouter(pool, requireAuth));
  router.use('/groups/:groupId/insights', createInsightsRouter(pool, requireAuth));
  router.use(
    '/billing',
    createBillingRouter(pool, requireAuth, {
      revenuecatWebhookSecret: appConfig.revenuecatWebhookSecret,
      revenuecatSecretKey: appConfig.revenuecatSecretKey,
      premiumEntitlementId: appConfig.premiumEntitlementId,
      razorpayKeyId: appConfig.razorpayKeyId,
      razorpayKeySecret: appConfig.razorpayKeySecret,
      razorpayWebhookSecret: appConfig.razorpayWebhookSecret,
      razorpayPlanId: appConfig.razorpayPlanId,
      premiumBetaDays: appConfig.premiumBetaDays,
    }),
  );
  // Premium for every member (API.md 77-80).
  const memberPremium = createMemberPremiumRouter(pool, requireAuth, appConfig.pipelineMaxInputChars);
  router.use('/me', memberPremium.me);
  // Voice typing and resume reading (API.md 81).
  router.use(
    '/me',
    createAssistRouter(requireAuth, {
      assistUrl: appConfig.assistUrl,
      pipelineApiKey: appConfig.pipelineApiKey,
    }),
  );
  router.use('/groups', memberPremium.groups);
  // Find people: branch first, tech filters (API.md 84). Before the
  // /users/:id routes so 'discover' is never read as an id.
  router.use('/users', createDiscoverRouter(pool, requireAuth));
  router.use('/users', createPeopleRouter(pool, requireAuth));
  router.use('/users', createProfilesRouter(pool, requireAuth));
  router.use('/users', createAccountRouter(pool, requireAuth));
  router.use('/media', createMediaRouter(pool));
  router.use('/events', createEventsRouter(pool, requireAuth, appConfig, opts.realtime ?? new RealtimeHub(pool)));

  return router;
}
