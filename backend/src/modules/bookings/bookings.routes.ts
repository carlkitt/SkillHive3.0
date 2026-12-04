import type { Deps } from '../../deps.js';
import type { Routes } from '../../http/routes.js';
import { authOf, idParam, parse } from '../../http/validate.js';
import {
  bookingListSchema,
  bookSchema,
  bookSlot,
  cancelMyBooking,
  declineBooking,
  declineSchema,
  getMyBooking,
  listMyBookings,
  listSlotBookings,
  myVouchers,
  quoteBooking,
  quoteSchema,
} from './bookings.service.js';
import {
  addCartItem,
  addCartItemSchema,
  checkout,
  checkoutSchema,
  getCart,
  removeCartItem,
  updateCartItem,
  updateCartItemSchema,
} from './cart.service.js';

/**
 * Booking, HiveCart and the tutor's booking tools (public listener). A learner only ever sees
 * their own bookings and cart; a tutor only the bookings on their own slots.
 */
export function registerBookingRoutes(deps: Deps, routes: Routes): void {
  const tutorOnly = { access: 'roles', roles: ['tutor'] } as const;

  // Before /bookings/:id, so "quote" isn't taken for an ID.
  routes.add({ method: 'get', path: '/bookings/quote', access: 'user' }, async (req, res) => {
    res.json(await quoteBooking(deps, authOf(req).userId, parse(quoteSchema, req.query)));
  });

  routes.add({ method: 'post', path: '/bookings', access: 'user' }, async (req, res) => {
    const input = parse(bookSchema, req.body ?? {});
    res.status(201).json(await bookSlot(deps, authOf(req).userId, input));
  });

  routes.add({ method: 'get', path: '/bookings', access: 'user' }, async (req, res) => {
    res.json(await listMyBookings(deps, authOf(req).userId, parse(bookingListSchema, req.query)));
  });

  routes.add({ method: 'get', path: '/bookings/:id', access: 'user' }, async (req, res) => {
    res.json({ booking: await getMyBooking(deps, authOf(req).userId, idParam(req)) });
  });

  routes.add({ method: 'post', path: '/bookings/:id/cancel', access: 'user' }, async (req, res) => {
    res.json({ booking: await cancelMyBooking(deps, authOf(req).userId, idParam(req)) });
  });

  routes.add({ method: 'get', path: '/vouchers', access: 'user' }, async (req, res) => {
    res.json({ vouchers: await myVouchers(authOf(req).userId) });
  });

  routes.add({ method: 'get', path: '/cart', access: 'user' }, async (req, res) => {
    res.json({ cart: await getCart(deps, authOf(req).userId) });
  });

  routes.add({ method: 'post', path: '/cart/items', access: 'user' }, async (req, res) => {
    const input = parse(addCartItemSchema, req.body ?? {});
    res.status(201).json({ cart: await addCartItem(deps, authOf(req).userId, input) });
  });

  routes.add({ method: 'patch', path: '/cart/items/:id', access: 'user' }, async (req, res) => {
    const input = parse(updateCartItemSchema, req.body ?? {});
    res.json({ cart: await updateCartItem(deps, authOf(req).userId, idParam(req), input) });
  });

  routes.add({ method: 'delete', path: '/cart/items/:id', access: 'user' }, async (req, res) => {
    res.json({ cart: await removeCartItem(deps, authOf(req).userId, idParam(req)) });
  });

  routes.add({ method: 'post', path: '/cart/checkout', access: 'user' }, async (req, res) => {
    const input = parse(checkoutSchema, req.body ?? {});
    res.json(await checkout(deps, authOf(req).userId, input));
  });

  routes.add({ method: 'get', path: '/tutor/slots/:id/bookings', ...tutorOnly }, async (req, res) => {
    res.json(await listSlotBookings(authOf(req).userId, idParam(req)));
  });

  routes.add({ method: 'post', path: '/tutor/bookings/:id/decline', ...tutorOnly }, async (req, res) => {
    const input = parse(declineSchema, req.body ?? {});
    res.json({ booking: await declineBooking(deps, authOf(req).userId, idParam(req), input) });
  });
}
