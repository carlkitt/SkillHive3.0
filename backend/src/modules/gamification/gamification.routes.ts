import type { Deps } from '../../deps.js';
import type { Routes } from '../../http/routes.js';
import { authOf, idParam, pageSchema, parse } from '../../http/validate.js';
import { getLeaderboard, getSeasons, leaderboardSchema, seasonsSchema } from './leaderboard.service.js';
import { claimMission, listMissions } from './missions.service.js';
import { listPointsHistory } from './points.service.js';
import { buySchema, buyShopItem, equipItem, listInventory, listShop, unequipItem, unequipSchema } from './shop.service.js';

/** Missions, points, shop, inventory and the leaderboard (public listener, signed in). */
export function registerGamificationRoutes(deps: Deps, routes: Routes): void {
  routes.add({ method: 'get', path: '/missions', access: 'user' }, async (req, res) => {
    res.json(await listMissions(deps, authOf(req).userId));
  });

  routes.add({ method: 'post', path: '/missions/:id/claim', access: 'user' }, async (req, res) => {
    res.json(await claimMission(deps, authOf(req).userId, idParam(req)));
  });

  routes.add({ method: 'get', path: '/points/history', access: 'user' }, async (req, res) => {
    res.json(await listPointsHistory(authOf(req).userId, parse(pageSchema, req.query)));
  });

  routes.add({ method: 'get', path: '/shop', access: 'user' }, async (req, res) => {
    res.json(await listShop(authOf(req).userId));
  });

  routes.add({ method: 'post', path: '/shop/:id/buy', access: 'user' }, async (req, res) => {
    const input = parse(buySchema, req.body ?? {});
    res.status(201).json(await buyShopItem(deps, authOf(req).userId, idParam(req), input));
  });

  routes.add({ method: 'get', path: '/inventory', access: 'user' }, async (req, res) => {
    res.json(await listInventory(authOf(req).userId));
  });

  routes.add({ method: 'post', path: '/inventory/unequip', access: 'user' }, async (req, res) => {
    const { kind } = parse(unequipSchema, req.body ?? {});
    res.json(await unequipItem(authOf(req).userId, kind));
  });

  routes.add({ method: 'post', path: '/inventory/:id/equip', access: 'user' }, async (req, res) => {
    res.json(await equipItem(authOf(req).userId, idParam(req)));
  });

  routes.add({ method: 'get', path: '/leaderboard', access: 'user' }, async (req, res) => {
    res.json(await getLeaderboard(deps, authOf(req).userId, parse(leaderboardSchema, req.query)));
  });

  // The Hall of Fame: each past month's top Student and top Tutor.
  routes.add({ method: 'get', path: '/leaderboard/seasons', access: 'user' }, async (req, res) => {
    res.json(await getSeasons(deps, parse(seasonsSchema, req.query)));
  });
}
