import type { Deps } from '../../deps.js';
import { badRequest } from '../../lib/errors.js';
import type { Routes } from '../../http/routes.js';
import { singleImage } from '../../http/upload.js';
import { idParam, parse } from '../../http/validate.js';
import {
  createCategory,
  createCategorySchema,
  createFeatured,
  createFeaturedSchema,
  deleteFeatured,
  featuredListSchema,
  listAdminCategories,
  listFeatured,
  updateCategory,
  updateCategorySchema,
  updateFeatured,
  updateFeaturedSchema,
} from '../catalog/admin-catalog.service.js';
import {
  createMission,
  createMissionSchema,
  createShopItem,
  createShopItemSchema,
  listAdminMissions,
  listAdminShopItems,
  setShopItemImage,
  updateMission,
  updateMissionSchema,
  updateShopItem,
  updateShopItemSchema,
} from '../gamification/admin-gamification.service.js';
import { adminContext, adminOnly } from './context.js';

/** The Catalog page: categories, featured tutors, shop items and vouchers, missions. */
export function registerAdminCatalogRoutes(deps: Deps, routes: Routes): void {
  routes.add({ method: 'get', path: '/admin/catalog/categories', ...adminOnly }, async (_req, res) => {
    res.json({ categories: await listAdminCategories() });
  });

  routes.add({ method: 'post', path: '/admin/catalog/categories', ...adminOnly }, async (req, res) => {
    res.status(201).json({ category: await createCategory(parse(createCategorySchema, req.body ?? {}), adminContext(req)) });
  });

  routes.add({ method: 'patch', path: '/admin/catalog/categories/:id', ...adminOnly }, async (req, res) => {
    res.json({ category: await updateCategory(idParam(req), parse(updateCategorySchema, req.body ?? {}), adminContext(req)) });
  });

  routes.add({ method: 'get', path: '/admin/catalog/featured', ...adminOnly }, async (req, res) => {
    res.json({ featured: await listFeatured(deps, parse(featuredListSchema, req.query)) });
  });

  routes.add({ method: 'post', path: '/admin/catalog/featured', ...adminOnly }, async (req, res) => {
    res.status(201).json({ featured: await createFeatured(deps, parse(createFeaturedSchema, req.body ?? {}), adminContext(req)) });
  });

  routes.add({ method: 'patch', path: '/admin/catalog/featured/:id', ...adminOnly }, async (req, res) => {
    res.json({ featured: await updateFeatured(deps, idParam(req), parse(updateFeaturedSchema, req.body ?? {}), adminContext(req)) });
  });

  routes.add({ method: 'delete', path: '/admin/catalog/featured/:id', ...adminOnly }, async (req, res) => {
    await deleteFeatured(idParam(req), adminContext(req));
    res.status(204).end();
  });

  routes.add({ method: 'get', path: '/admin/catalog/shop-items', ...adminOnly }, async (_req, res) => {
    res.json({ items: await listAdminShopItems() });
  });

  routes.add({ method: 'post', path: '/admin/catalog/shop-items', ...adminOnly }, async (req, res) => {
    res.status(201).json({ item: await createShopItem(parse(createShopItemSchema, req.body ?? {}), adminContext(req)) });
  });

  routes.add({ method: 'patch', path: '/admin/catalog/shop-items/:id', ...adminOnly }, async (req, res) => {
    res.json({ item: await updateShopItem(idParam(req), parse(updateShopItemSchema, req.body ?? {}), adminContext(req)) });
  });

  routes.add({ method: 'post', path: '/admin/catalog/shop-items/:id/image', ...adminOnly }, singleImage('image'), async (req, res) => {
    if (!req.file) throw badRequest('file_required', 'Choose an image to upload.');
    res.json({ item: await setShopItemImage(deps, idParam(req), req.file.buffer, adminContext(req)) });
  });

  routes.add({ method: 'get', path: '/admin/catalog/missions', ...adminOnly }, async (_req, res) => {
    res.json({ missions: await listAdminMissions() });
  });

  routes.add({ method: 'post', path: '/admin/catalog/missions', ...adminOnly }, async (req, res) => {
    res.status(201).json({ mission: await createMission(parse(createMissionSchema, req.body ?? {}), adminContext(req)) });
  });

  routes.add({ method: 'patch', path: '/admin/catalog/missions/:id', ...adminOnly }, async (req, res) => {
    res.json({ mission: await updateMission(idParam(req), parse(updateMissionSchema, req.body ?? {}), adminContext(req)) });
  });
}
