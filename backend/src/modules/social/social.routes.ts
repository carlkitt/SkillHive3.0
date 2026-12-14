import type { Deps } from '../../deps.js';
import type { RateLimits } from '../../http/rate-limit.js';
import type { Routes } from '../../http/routes.js';
import { authOf, idParam, pageSchema, parse } from '../../http/validate.js';
import { feedSchema, getFeed } from './feed.service.js';
import { followSchema, followSettingsSchema, followTutor, listFollowing, setFollowNotify, unfollowTutor } from './follows.service.js';
import { listReactions, reactionSchema, removeReaction, setReaction, whoReactedSchema } from './reactions.service.js';

/** The feed on Home, following tutors, and reactions (FEED_PLAN), on the public listener. */
export function registerSocialRoutes(deps: Deps, routes: Routes, limits: RateLimits): void {
  // Guests scroll the feed too; a signed-in user also sees their own reactions and follows.
  routes.add({ method: 'get', path: '/feed', access: 'optional' }, async (req, res) => {
    res.json(await getFeed(deps, req.auth?.userId ?? null, parse(feedSchema, req.query)));
  });

  routes.add({ method: 'put', path: '/sessions/:id/reaction', access: 'user' }, limits.social, async (req, res) => {
    const { kind } = parse(reactionSchema, req.body ?? {});
    res.json({ reactions: await setReaction(authOf(req).userId, idParam(req), kind) });
  });

  routes.add({ method: 'delete', path: '/sessions/:id/reaction', access: 'user' }, limits.social, async (req, res) => {
    res.json({ reactions: await removeReaction(authOf(req).userId, idParam(req)) });
  });

  // Who reacted: names are for signed-in users only (F4).
  routes.add({ method: 'get', path: '/sessions/:id/reactions', access: 'user' }, async (req, res) => {
    res.json(await listReactions(authOf(req).userId, idParam(req), parse(whoReactedSchema, req.query)));
  });

  routes.add({ method: 'put', path: '/tutors/:id/follow', access: 'user' }, limits.social, async (req, res) => {
    res.json({ follow: await followTutor(deps, authOf(req).userId, idParam(req), parse(followSchema, req.body ?? {})) });
  });

  routes.add({ method: 'patch', path: '/tutors/:id/follow', access: 'user' }, limits.social, async (req, res) => {
    res.json({ follow: await setFollowNotify(authOf(req).userId, idParam(req), parse(followSettingsSchema, req.body ?? {})) });
  });

  routes.add({ method: 'delete', path: '/tutors/:id/follow', access: 'user' }, limits.social, async (req, res) => {
    res.json({ follow: await unfollowTutor(authOf(req).userId, idParam(req)) });
  });

  routes.add({ method: 'get', path: '/me/following', access: 'user' }, async (req, res) => {
    res.json(await listFollowing(authOf(req).userId, parse(pageSchema, req.query)));
  });
}
