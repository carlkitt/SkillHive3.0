import type { Deps } from '../../deps.js';
import type { Routes } from '../../http/routes.js';
import { registerAdminLiveRoutes } from '../live/live.routes.js';
import { registerAdminCatalogRoutes } from './catalog.routes.js';
import { registerAdminContentRoutes } from './content.routes.js';
import { registerAdminInsightRoutes } from './insights.routes.js';
import { registerAdminMoneyRoutes } from './money.routes.js';
import { registerAdminRegistrationRoutes } from './registrations.routes.js';
import { registerAdminSupportRoutes } from './support.routes.js';
import { registerAdminUserRoutes } from './users.routes.js';

/**
 * Every /admin route. Registered on the admin listener only (tailnet-only, port 4001), so none
 * of them exist on the internet-facing listener; each one also requires the admin role.
 */
export function registerAdminRoutes(deps: Deps, routes: Routes): void {
  registerAdminInsightRoutes(deps, routes);
  registerAdminRegistrationRoutes(deps, routes);
  registerAdminUserRoutes(deps, routes);
  registerAdminMoneyRoutes(deps, routes);
  registerAdminLiveRoutes(deps, routes);
  registerAdminCatalogRoutes(deps, routes);
  registerAdminContentRoutes(deps, routes);
  registerAdminSupportRoutes(deps, routes);
}
