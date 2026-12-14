/**
 * The demo seed: a small, believable SkillHive for development and demonstrations. Everything
 * goes through the same services the apps call (sign-up and approval, sessions and slots,
 * booking, going live, reviews, the shop, chat), so the Honey and points ledgers balance and
 * every screen has something to show. Past classes are made by moving the services' clock back:
 * slots are opened, booked, taught, ended and reviewed "days ago".
 *
 * All people here are made up. Every demo account uses DEMO_PASSWORD.
 */
import { Types } from 'mongoose';
import sharp from 'sharp';
import { withTransaction } from '../../db/connect.js';
import type { Deps } from '../../deps.js';
import { Payment } from '../../models/payment.js';
import { User } from '../../models/user.js';
import type { AdminContext } from '../admin/context.js';
import { recordAudit } from '../audit/audit.service.js';
import { hashPassword } from '../auth/passwords.js';
import { bookSchema, bookSlot } from '../bookings/bookings.service.js';
import { addCartItem, addCartItemSchema } from '../bookings/cart.service.js';
import { createCategory, createCategorySchema, createFeatured, createFeaturedSchema } from '../catalog/admin-catalog.service.js';
import { sendMessage, sendMessageSchema, startConversation, startConversationSchema } from '../chat/chat.service.js';
import { createShopItem, createShopItemSchema, setShopItemImage } from '../gamification/admin-gamification.service.js';
import { ensureDefaultMissions } from '../gamification/missions.service.js';
import { changePoints } from '../gamification/points.service.js';
import { buySchema, buyShopItem, equipItem } from '../gamification/shop.service.js';
import { targetProblems } from '../import/v1-import.js';
import { endLive, goLive } from '../live/live.service.js';
import { approveRegistration, registerSchema, submitRegistration } from '../registrations/registrations.service.js';
import { importRoster } from '../registrations/roster.service.js';
import type { ReactionKind } from '../../models/reaction.js';
import { addSessionPicture } from '../pictures/pictures.service.js';
import { reviewBooking, reviewSchema } from '../reviews/reviews.service.js';
import { followTutor } from '../social/follows.service.js';
import { setReaction } from '../social/reactions.service.js';
import { applyTutorSchema, submitTutorApplication, tutorProfileSchema, updateTutorProfile } from '../tutor/applications.service.js';
import { createSession, createSessionSchema } from '../tutor/sessions.service.js';
import { createSlotsSchema, createSlots, getSeatLimit } from '../tutor/slots.service.js';
import { updateSelf } from '../users/users.service.js';
import { gcashAccountSchema, requestCashout, setCashoutAccount } from '../wallet/cashouts.service.js';
import { localDate, quoteTopup, zonedDateTime } from '../wallet/money.js';
import { randomCode } from '../../lib/crypto.js';
import { credit, getWallet } from '../wallet/wallet.service.js';
import { AppError } from '../../lib/errors.js';

export const DEMO_PASSWORD = 'honeybee123';
export const DEMO_ADMIN = 'admin';

const DAY = 24 * 60 * 60_000;
const MINUTE = 60_000;

export class SeedError extends AppError {
  constructor(message: string) {
    super(409, 'seed_refused', message);
  }
}

export interface SeedAccount {
  username: string;
  fullName: string;
  roles: string[];
  note: string;
}

export interface SeedReport {
  password: string;
  accounts: SeedAccount[];
  pendingSignUps: string[];
  counts: Record<string, number>;
}

// ---------------------------------------------------------------------------------------------
// The people and what they teach

interface Person {
  key: string;
  studentId: string;
  fullName: string;
  course: string;
  yearLevel: number;
  college: string;
  username: string;
  email?: string;
  bio?: string;
}

const CCS = 'College of Computer Studies';
const CAS = 'College of Arts and Sciences';
const CED = 'College of Education';
const CBA = 'College of Business and Accountancy';

const TUTORS = [
  {
    key: 'maria',
    studentId: '202100142',
    fullName: 'Maria Santos',
    course: 'BS Computer Science',
    yearLevel: 4,
    college: CCS,
    username: 'maria.santos',
    email: 'maria.santos@demo.skillhive.local',
    bio: 'Fourth-year CS student and programming lab assistant. I like making code feel less scary.',
    level: 7,
    headline: 'Patient programming tutor for first and second years',
    skills: ['Python', 'Java', 'Web Development', 'Problem Solving'],
    categories: ['programming'],
  },
  {
    key: 'jorge',
    studentId: '202100587',
    fullName: 'Jorge Mirano',
    course: 'BS Information Technology',
    yearLevel: 4,
    college: CCS,
    username: 'jorge.mirano',
    bio: 'IT senior, freelance UI designer, and database nerd.',
    level: 5,
    headline: 'Databases by day, UI design by night',
    skills: ['SQL', 'Figma', 'UI Design'],
    categories: ['programming', 'design-and-multimedia'],
  },
  {
    key: 'liza',
    studentId: '202200231',
    fullName: 'Liza Moreno',
    course: 'BSEd Mathematics',
    yearLevel: 3,
    college: CED,
    username: 'liza.moreno',
    bio: 'Future math teacher. Calculus and statistics, one step at a time.',
    level: 3,
    headline: 'Math explained slowly and clearly',
    skills: ['Calculus', 'Statistics', 'Physics'],
    categories: ['mathematics', 'sciences'],
  },
  {
    key: 'rico',
    studentId: '202300418',
    fullName: 'Rico Tan',
    course: 'BS Accountancy',
    yearLevel: 2,
    college: CBA,
    username: 'rico.tan',
    level: 1,
    headline: 'Accounting basics and confident presentations',
    skills: ['Accounting', 'Public Speaking'],
    categories: ['business-and-accounting', 'languages-and-writing'],
  },
] as const satisfies readonly (Person & { level: number; headline: string; skills: string[]; categories: string[] })[];

const LEARNERS = [
  { key: 'ana', studentId: '202400112', fullName: 'Ana Lopez', course: 'BS Information Technology', yearLevel: 1, college: CCS, username: 'ana.lopez', email: 'ana.lopez@demo.skillhive.local', bio: 'First year IT. Learning Python and loving it.' },
  { key: 'miguel', studentId: '202300765', fullName: 'Miguel Bautista', course: 'BS Computer Science', yearLevel: 2, college: CCS, username: 'miguel.bautista' },
  { key: 'jessa', studentId: '202400309', fullName: 'Jessa Cruz', course: 'BS Biology', yearLevel: 1, college: CAS, username: 'jessa.cruz' },
  { key: 'daniel', studentId: '202200874', fullName: 'Daniel Gomez', course: 'BS Information Technology', yearLevel: 3, college: CCS, username: 'daniel.gomez' },
  { key: 'karen', studentId: '202400455', fullName: 'Karen Villanueva', course: 'BS Business Administration', yearLevel: 1, college: CBA, username: 'karen.villanueva' },
] as const satisfies readonly Person[];

/** Sign-ups left for the admin to review: one matches the roster exactly, one roughly, one not at all. */
const PENDING = [
  { studentId: '202400521', fullName: 'Paolo Reyes', course: 'BS Computer Science', yearLevel: 1, college: CCS, username: 'paolo.reyes' },
  { studentId: '202300932', fullName: 'Bea Dizon', course: 'BS Psychology', yearLevel: 2, college: CAS, username: 'bea.dizon' },
  { studentId: '202400777', fullName: 'Mark Javier', course: 'BS Information Technology', yearLevel: 1, college: CCS, username: 'mark.javier', wantsToTutor: true },
] as const;

const ROSTER_ONLY = [
  ['202300932', 'Beatriz Dizon', 'BS Psychology', 2, CAS, 'B'],
  ['202400603', 'Kristine Aquino', 'BS Nursing', 1, CAS, 'A'],
  ['202300144', 'Joshua Ramos', 'BS Civil Engineering', 2, 'College of Engineering', 'C'],
  ['202200559', 'Angela Flores', 'BSEd English', 3, CED, 'A'],
  ['202100893', 'Carlo Mendoza', 'BS Accountancy', 4, CBA, 'B'],
] as const;

const CATEGORIES = [
  { name: 'Programming', slug: 'programming', icon: 'code', color: '#F7A21B', description: 'Python, Java, web development and problem solving.' },
  { name: 'Mathematics', slug: 'mathematics', icon: 'calculate', color: '#6E5BD8', description: 'Algebra, calculus and statistics.' },
  { name: 'Sciences', slug: 'sciences', icon: 'science', color: '#2E9E6B', description: 'Physics, chemistry and biology.' },
  { name: 'Languages and Writing', slug: 'languages-and-writing', icon: 'translate', color: '#E4572E', description: 'English, Filipino, essays and speaking.' },
  { name: 'Design and Multimedia', slug: 'design-and-multimedia', icon: 'palette', color: '#2D7DD2', description: 'UI design, graphics and video.' },
  { name: 'Business and Accounting', slug: 'business-and-accounting', icon: 'business_center', color: '#C2185B', description: 'Accounting, marketing and finance.' },
] as const;

type CategorySlug = (typeof CATEGORIES)[number]['slug'];
type TutorKey = (typeof TUTORS)[number]['key'];
type LearnerKey = (typeof LEARNERS)[number]['key'];

const SESSIONS = [
  { key: 'python', tutor: 'maria', category: 'programming', title: 'Python Basics: From Zero to Loops', priceHoney: 40, skills: ['Python', 'Problem Solving'], description: 'Variables, conditions and loops with small exercises you finish in class. For complete beginners.' },
  { key: 'java', tutor: 'maria', category: 'programming', title: 'Java OOP for CS 2', priceHoney: 60, skills: ['Java', 'OOP'], description: 'Classes, objects, inheritance and interfaces, explained with one small project we build together.' },
  { key: 'web', tutor: 'maria', category: 'programming', title: 'Build Your First Web Page', priceHoney: 50, skills: ['HTML', 'CSS', 'JavaScript'], description: 'Make and publish a one-page site with HTML and CSS, then add a little JavaScript.' },
  { key: 'sql', tutor: 'jorge', category: 'programming', title: 'Database Design and SQL Queries', priceHoney: 55, skills: ['SQL', 'MySQL', 'ERD'], description: 'From an ER diagram to tables, joins and GROUP BY. Bring your project database if you have one.' },
  { key: 'figma', tutor: 'jorge', category: 'design-and-multimedia', title: 'UI Design in Figma', priceHoney: 45, skills: ['Figma', 'UI Design'], description: 'Frames, auto layout and components: design a simple mobile screen from scratch.' },
  { key: 'calculus', tutor: 'liza', category: 'mathematics', title: 'Calculus I: Limits and Derivatives', priceHoney: 50, skills: ['Calculus', 'Limits', 'Derivatives'], description: 'Limits you can picture, then the derivative rules, with plenty of worked problems.' },
  { key: 'stats', tutor: 'liza', category: 'mathematics', title: 'Statistics Made Simple', priceHoney: 40, skills: ['Statistics', 'Probability'], description: 'Mean, standard deviation, probability and the normal curve for your research subjects.' },
  { key: 'physics', tutor: 'liza', category: 'sciences', title: 'General Physics: Kinematics', priceHoney: 45, skills: ['Physics', 'Kinematics'], description: 'Motion in one and two dimensions, with a problem-solving routine that works every time.' },
  { key: 'accounting', tutor: 'rico', category: 'business-and-accounting', title: 'Fundamentals of Accounting', priceHoney: 35, skills: ['Accounting', 'Journal Entries'], description: 'The accounting equation, debits and credits, and journal entries until they click.' },
  { key: 'speaking', tutor: 'rico', category: 'languages-and-writing', title: 'Business English and Presentations', priceHoney: 30, skills: ['Public Speaking', 'Business Writing'], description: 'Plan a short talk, practise it, and get friendly feedback. Good before reporting in class.' },
] as const satisfies readonly { key: string; tutor: TutorKey; category: CategorySlug; title: string; priceHoney: number; skills: string[]; description: string }[];

type SessionKey = (typeof SESSIONS)[number]['key'];

interface ClassPlan {
  session: SessionKey;
  /** Days from today (negative = past). */
  day: number;
  from: string;
  to: string;
  mode: 'online' | 'face_to_face';
  venue?: string;
  capacity: number;
  topic?: string;
  /** What the topic covers. */
  description?: string;
  /** The topic's own price; the session's when left out. */
  priceHoney?: number;
  learners: LearnerKey[];
}

/** Classes that already happened, each with its reviews (learner → stars, comment). */
const PAST: (ClassPlan & { reviews: Partial<Record<LearnerKey, [number, string]>> })[] = [
  {
    session: 'python', day: -12, from: '09:00', to: '10:30', mode: 'face_to_face', venue: 'Computer Lab 1, CCS Building', capacity: 10,
    topic: 'Variables and conditions', learners: ['ana', 'miguel', 'jessa'],
    reviews: { ana: [5, 'Loops finally make sense. Very patient!'], miguel: [5, 'Clear and fun. The exercises helped a lot.'], jessa: [4, 'Good pace for a non-CS student.'] },
  },
  {
    session: 'calculus', day: -10, from: '13:00', to: '14:30', mode: 'face_to_face', venue: 'Room 204, Education Building', capacity: 5,
    learners: ['ana', 'daniel'],
    reviews: { ana: [5, 'I passed my quiz the next day!'], daniel: [4, 'Helpful examples, a bit fast at the end.'] },
  },
  {
    session: 'java', day: -7, from: '15:00', to: '16:30', mode: 'face_to_face', venue: 'Computer Lab 2, CCS Building', capacity: 10,
    topic: 'Inheritance and interfaces', learners: ['miguel', 'daniel', 'karen'],
    reviews: { miguel: [5, 'Best explanation of interfaces I have heard.'], daniel: [4, ''] },
  },
  {
    session: 'sql', day: -5, from: '10:00', to: '11:30', mode: 'face_to_face', venue: 'Room 301, CCS Building', capacity: 10,
    learners: ['ana', 'jessa'],
    reviews: { ana: [4, 'Joins are less confusing now.'], jessa: [5, 'Sir Jorge is great at drawing ER diagrams.'] },
  },
  {
    session: 'accounting', day: -3, from: '14:00', to: '15:00', mode: 'face_to_face', venue: 'CBA Lobby Study Area', capacity: 2,
    learners: ['karen', 'jessa'],
    reviews: { karen: [5, 'Debits and credits finally clicked. Thank you!'] },
  },
];

/** Classes still to come; some already booked (Rico's accounting class is full). */
const UPCOMING: ClassPlan[] = [
  {
    session: 'python', day: 1, from: '18:00', to: '19:30', mode: 'online', capacity: 15, topic: 'Lists and for loops', priceHoney: 40,
    description: 'Store many values in a list, then walk through them with for loops. You leave with a small grade calculator.',
    learners: ['karen', 'daniel'],
  },
  { session: 'figma', day: 2, from: '13:00', to: '14:30', mode: 'online', capacity: 8, learners: ['miguel'] },
  { session: 'accounting', day: 2, from: '16:00', to: '17:00', mode: 'face_to_face', venue: 'CBA Lobby Study Area', capacity: 2, learners: ['ana', 'miguel'] },
  { session: 'web', day: 3, from: '10:00', to: '12:00', mode: 'face_to_face', venue: 'Computer Lab 2, CCS Building', capacity: 20, learners: ['ana', 'jessa'] },
  { session: 'stats', day: 4, from: '09:00', to: '10:30', mode: 'online', capacity: 5, topic: 'The normal curve', learners: ['jessa'] },
  { session: 'speaking', day: 5, from: '17:00', to: '18:00', mode: 'online', capacity: 2, learners: [] },
  {
    session: 'java', day: 6, from: '15:00', to: '16:30', mode: 'online', capacity: 10, topic: 'Exceptions and file I/O', priceHoney: 70,
    description: 'Catch what goes wrong, then read and write files safely. We finish a small to-do app that saves its list.',
    learners: [],
  },
  {
    session: 'python', day: 8, from: '18:00', to: '19:30', mode: 'online', capacity: 15, topic: 'Functions', priceHoney: 55,
    description: 'Write your own functions with parameters and return values, and split one long program into tidy pieces.',
    learners: [],
  },
  { session: 'sql', day: 8, from: '10:00', to: '11:30', mode: 'face_to_face', venue: 'Room 301, CCS Building', capacity: 10, learners: [] },
  { session: 'calculus', day: 9, from: '13:00', to: '14:30', mode: 'face_to_face', venue: 'Room 204, Education Building', capacity: 5, learners: [] },
  { session: 'physics', day: 11, from: '15:00', to: '16:30', mode: 'online', capacity: 5, learners: [] },
];

/** GCash top-ups in pesos, enough for every booking above. */
const TOPUPS: Record<LearnerKey, number> = { ana: 500, miguel: 300, jessa: 400, daniel: 200, karen: 200 };

/** Starting points (an admin grant), then what each person buys and wears. */
const POINTS: Partial<Record<TutorKey | LearnerKey, number>> = { ana: 600, miguel: 300, jessa: 450, daniel: 150, karen: 200, maria: 900, jorge: 400 };

const SHOP = [
  { key: 'honeycomb', kind: 'border', name: 'Honeycomb Border', description: 'A warm amber ring of honeycomb.', pricePoints: 200, color: '#F7A21B', accent: '#FFD166' },
  { key: 'golden', kind: 'border', name: 'Golden Hex Border', description: 'For bees who shine.', pricePoints: 300, color: '#D4A017', accent: '#FFF3B0' },
  { key: 'leafy', kind: 'border', name: 'Meadow Border', description: 'Fresh green, like a field of clover.', pricePoints: 150, color: '#2E9E6B', accent: '#A7E8BD' },
  { key: 'midnight', kind: 'border', name: 'Midnight Hive Border', description: 'Deep purple for night owls. Level 4 and up.', pricePoints: 500, minLevel: 4, color: '#4B3F99', accent: '#B8AEF0' },
  { key: 'early', kind: 'badge', name: 'Early Bee Badge', description: 'One of the first bees in the hive.', pricePoints: 100, color: '#FFB703', accent: '#FB8500' },
  { key: 'busy', kind: 'badge', name: 'Busy Bee Badge', description: 'Always learning something.', pricePoints: 120, color: '#2D7DD2', accent: '#97C8F0' },
  { key: 'helper', kind: 'badge', name: 'Helper Bee Badge', description: 'Shares what they know.', pricePoints: 250, color: '#E4572E', accent: '#F6B5A0' },
  { key: 'queen', kind: 'badge', name: 'Queen Bee Badge', description: 'For experienced tutors. Level 5 and up.', pricePoints: 400, minLevel: 5, color: '#C2185B', accent: '#F8BBD0' },
  { key: 'hive10', kind: 'voucher', name: '10% off a session', description: 'Use it when you book any session.', pricePoints: 150, voucher: { percentOff: 10, code: 'HIVE10' }, color: '#6E5BD8', accent: '#D1CBF5' },
  { key: 'honey20', kind: 'voucher', name: '20 Honey off', description: 'Takes 20 Honey off one booking.', pricePoints: 250, voucher: { honeyOff: 20, code: 'HONEY20' }, color: '#7CB518', accent: '#D7F0A8' },
] as const satisfies readonly {
  key: string;
  kind: 'border' | 'badge' | 'voucher';
  name: string;
  description: string;
  pricePoints: number;
  minLevel?: number;
  voucher?: { percentOff?: number; honeyOff?: number; code: string };
  color: string;
  accent: string;
}[];

type ShopKey = (typeof SHOP)[number]['key'];

const PURCHASES: { who: TutorKey | LearnerKey; item: ShopKey; wear?: boolean }[] = [
  { who: 'ana', item: 'honeycomb', wear: true },
  { who: 'ana', item: 'early', wear: true },
  { who: 'ana', item: 'hive10' },
  { who: 'jessa', item: 'leafy', wear: true },
  { who: 'jessa', item: 'busy', wear: true },
  { who: 'miguel', item: 'busy', wear: true },
  { who: 'maria', item: 'golden', wear: true },
  { who: 'maria', item: 'queen', wear: true },
  { who: 'jorge', item: 'helper', wear: true },
];

// ---------------------------------------------------------------------------------------------
// Artwork for the shop: simple shapes, no text, drawn as SVG and stored like an upload.

function hexagon(cx: number, cy: number, r: number): string {
  return Array.from({ length: 6 }, (_, k) => {
    const a = ((-90 + 60 * k) * Math.PI) / 180;
    return `${(cx + r * Math.cos(a)).toFixed(1)},${(cy + r * Math.sin(a)).toFixed(1)}`;
  }).join(' ');
}

function shopArt(kind: 'border' | 'badge' | 'voucher', color: string, accent: string): Promise<Buffer> {
  let body: string;
  if (kind === 'border') {
    const cells = Array.from({ length: 12 }, (_, k) => {
      const a = ((-90 + 30 * k) * Math.PI) / 180;
      return `<polygon points="${hexagon(256 + 226 * Math.cos(a), 256 + 226 * Math.sin(a), 22)}" fill="${accent}" stroke="${color}" stroke-width="5"/>`;
    }).join('');
    body = `<polygon points="${hexagon(256, 256, 228)}" fill="none" stroke="${color}" stroke-width="30" stroke-linejoin="round"/>${cells}`;
  } else if (kind === 'badge') {
    body =
      `<polygon points="${hexagon(256, 256, 230)}" fill="${color}" stroke="${accent}" stroke-width="22" stroke-linejoin="round"/>` +
      `<polygon points="${hexagon(256, 256, 120)}" fill="${accent}"/>` +
      `<circle cx="256" cy="256" r="48" fill="${color}"/>`;
  } else {
    body =
      `<rect x="16" y="136" width="480" height="240" rx="36" fill="${color}"/>` +
      `<line x1="176" y1="160" x2="176" y2="352" stroke="${accent}" stroke-width="10" stroke-dasharray="18 14"/>` +
      `<circle cx="16" cy="256" r="34" fill="#FFFFFF"/><circle cx="496" cy="256" r="34" fill="#FFFFFF"/>` +
      `<polygon points="${hexagon(336, 256, 76)}" fill="${accent}"/>`;
  }
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="0 0 512 512">${body}</svg>`;
  return sharp(Buffer.from(svg)).png().toBuffer();
}

/** A plain stand-in for a school ID photo on the pending sign-ups. */
function idCardArt(color: string): Promise<Buffer> {
  const svg =
    `<svg xmlns="http://www.w3.org/2000/svg" width="800" height="500" viewBox="0 0 800 500">` +
    `<rect width="800" height="500" rx="28" fill="#FFF8E7"/><rect width="800" height="110" rx="28" fill="${color}"/>` +
    `<rect x="48" y="150" width="220" height="280" rx="16" fill="#E0D6C2"/><circle cx="158" cy="250" r="62" fill="#BFAF94"/>` +
    `<rect x="70" y="330" width="176" height="80" rx="40" fill="#BFAF94"/>` +
    `<rect x="310" y="170" width="420" height="34" rx="10" fill="#D9CDB4"/><rect x="310" y="240" width="320" height="26" rx="8" fill="#E5DBC6"/>` +
    `<rect x="310" y="300" width="360" height="26" rx="8" fill="#E5DBC6"/><rect x="310" y="360" width="240" height="26" rx="8" fill="#E5DBC6"/></svg>`;
  return sharp(Buffer.from(svg)).png().toBuffer();
}

/** How many pictures each session shows in the feed: every layout from none to six. */
const PICTURES: Record<SessionKey, number> = {
  python: 3,
  java: 1,
  web: 4,
  sql: 2,
  figma: 6,
  calculus: 2,
  stats: 0,
  physics: 1,
  accounting: 5,
  speaking: 0,
};

/** Learners following tutors (FEED_PLAN): they hear about the classes those tutors open below. */
const FOLLOWS: [LearnerKey, TutorKey][] = [
  ['ana', 'maria'],
  ['ana', 'liza'],
  ['miguel', 'jorge'],
  ['miguel', 'maria'],
  ['jessa', 'liza'],
  ['karen', 'maria'],
  ['daniel', 'jorge'],
];

/** Reactions to sessions in the feed. */
const REACTIONS: [LearnerKey | TutorKey, SessionKey, ReactionKind][] = [
  ['ana', 'python', 'love'],
  ['miguel', 'python', 'like'],
  ['karen', 'python', 'like'],
  ['jessa', 'python', 'wow'],
  ['ana', 'calculus', 'like'],
  ['jessa', 'calculus', 'love'],
  ['miguel', 'figma', 'love'],
  ['daniel', 'figma', 'wow'],
  ['karen', 'figma', 'haha'],
  ['liza', 'web', 'like'],
  ['miguel', 'sql', 'like'],
  ['ana', 'accounting', 'sad'],
];

const hexPoints = (cx: number, cy: number, r: number) =>
  Array.from({ length: 6 }, (_, i) => {
    const a = (Math.PI / 3) * i + Math.PI / 6;
    return `${(cx + r * Math.cos(a)).toFixed(1)},${(cy + r * Math.sin(a)).toFixed(1)}`;
  }).join(' ');

/**
 * A made-up class picture in the category's colour: a honeycomb, a laptop with code, a notebook
 * or a board with a chart. Shapes only: text in an SVG would depend on the fonts of the PC
 * running the seed.
 */
function sessionArt(color: string, scene: number, portrait: boolean): Promise<Buffer> {
  const w = portrait ? 1000 : 1600;
  const h = portrait ? 1250 : 1000;
  const cx = w / 2;
  const cy = h / 2;
  const u = Math.min(w, h) / 10;
  let body = '';
  switch (scene % 4) {
    case 0:
      for (let row = -1; row < h / (u * 1.5) + 1; row++) {
        for (let col = -1; col < w / (u * 1.75) + 1; col++) {
          const x = col * u * 1.75 + (row % 2 ? u * 0.87 : 0);
          const y = row * u * 1.5;
          const opacity = ((row * 7 + col * 3) % 5) / 10 + 0.08;
          body += `<polygon points="${hexPoints(x, y, u * 0.82)}" fill="#FFFFFF" fill-opacity="${opacity.toFixed(2)}"/>`;
        }
      }
      body += `<polygon points="${hexPoints(cx, cy, u * 2.4)}" fill="#FFE07A" stroke="#22180F" stroke-width="${u * 0.12}"/>`;
      break;
    case 1:
      body +=
        `<rect x="${cx - u * 3.6}" y="${cy - u * 2.6}" width="${u * 7.2}" height="${u * 4.6}" rx="${u * 0.3}" fill="#22180F"/>` +
        `<rect x="${cx - u * 3.3}" y="${cy - u * 2.3}" width="${u * 6.6}" height="${u * 4}" rx="${u * 0.12}" fill="#2B2B3A"/>` +
        `<path d="M${cx - u * 4.4} ${cy + u * 2.3} h${u * 8.8} l${-u * 0.5} ${u * 0.7} h${-u * 7.8} z" fill="#E5DBC6"/>`;
      for (let i = 0; i < 7; i++) {
        const lw = [3.8, 2.6, 4.6, 1.8, 3.2, 4.2, 2.2][i]! * u;
        const fill = ['#FFE07A', '#8FD3FF', '#F7A21B', '#B8AEF0', '#A7E8BD', '#FFFFFF', '#F6B5A0'][i]!;
        body += `<rect x="${cx - u * 2.9 + (i % 3) * u * 0.4}" y="${cy - u * 1.9 + i * u * 0.5}" width="${lw}" height="${u * 0.22}" rx="${u * 0.11}" fill="${fill}"/>`;
      }
      break;
    case 2:
      body += `<rect x="${cx - u * 2.6}" y="${cy - u * 3.4}" width="${u * 5.2}" height="${u * 6.8}" rx="${u * 0.25}" fill="#FFFDF6" transform="rotate(-6 ${cx} ${cy})"/>`;
      for (let i = 0; i < 9; i++) {
        body += `<rect x="${cx - u * 2}" y="${cy - u * 2.6 + i * u * 0.62}" width="${u * (i % 3 === 2 ? 2.6 : 4)}" height="${u * 0.1}" fill="${color}" fill-opacity="0.55" transform="rotate(-6 ${cx} ${cy})"/>`;
      }
      body += `<rect x="${cx + u * 2.4}" y="${cy - u * 3}" width="${u * 0.45}" height="${u * 5.6}" rx="${u * 0.1}" fill="#F7A21B" transform="rotate(18 ${cx} ${cy})"/>`;
      break;
    default:
      body += `<rect x="${cx - u * 4}" y="${cy - u * 3}" width="${u * 8}" height="${u * 6}" rx="${u * 0.3}" fill="#FFFFFF" stroke="#22180F" stroke-width="${u * 0.12}"/>`;
      for (let i = 0; i < 5; i++) {
        const bh = [1.6, 3.2, 2.2, 4.2, 2.8][i]! * u;
        body += `<rect x="${cx - u * 3 + i * u * 1.25}" y="${cy + u * 2.2 - bh}" width="${u * 0.8}" height="${bh}" rx="${u * 0.12}" fill="${i % 2 ? color : '#F7A21B'}"/>`;
      }
      body += `<rect x="${cx - u * 3.3}" y="${cy + u * 2.2}" width="${u * 6.6}" height="${u * 0.1}" fill="#22180F"/>`;
  }
  const svg =
    `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}">` +
    `<defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="${color}"/>` +
    `<stop offset="1" stop-color="${color}" stop-opacity="0.55"/></linearGradient></defs>` +
    `<rect width="${w}" height="${h}" fill="#FFF8E7"/><rect width="${w}" height="${h}" fill="url(#g)"/>${body}</svg>`;
  return sharp(Buffer.from(svg)).jpeg({ quality: 88 }).toBuffer();
}

// ---------------------------------------------------------------------------------------------

/**
 * Fills an empty database with the demo. Refuses in production and on a database that already
 * has SkillHive data (accounts, sessions, ledgers...), so it can't mix with real records.
 */
export async function seedDemo(deps: Deps): Promise<SeedReport> {
  if (deps.config.isProduction) throw new SeedError('The demo seed is for development. It never runs with NODE_ENV=production.');
  const problems = await targetProblems();
  if (problems.length) {
    throw new SeedError(`This database already has SkillHive data (${problems.join(', ')}). Point MONGODB_URI at a new, empty database.`);
  }
  if (await User.exists({ username: DEMO_ADMIN })) {
    throw new SeedError(`An account named "${DEMO_ADMIN}" already exists. Seed into a new, empty database.`);
  }
  await ensureDefaultMissions();

  // The services read the time from deps.now(); `at` moves it for the classes in the past.
  let at: Date | null = null;
  const d: Deps = { ...deps, now: () => at ?? deps.now() };
  const today = deps.now();
  const tz = deps.config.timezone;
  const when = (day: number, time: string) => zonedDateTime(localDate(new Date(today.getTime() + day * DAY), tz), time, tz);

  const accounts: SeedAccount[] = [];
  const passwordHash = await hashPassword(DEMO_PASSWORD, deps.config.auth.bcryptRounds);

  // The admin.
  const [admin] = await User.create([{ username: DEMO_ADMIN, fullName: 'Hive Admin', passwordHash, roles: ['admin'] }]);
  const ctx: AdminContext = { adminId: String(admin!._id), meta: {} };
  accounts.push({ username: DEMO_ADMIN, fullName: 'Hive Admin', roles: ['admin'], note: 'admin app (tailnet listener)' });

  // The honeycomb.
  const categoryIds = new Map<CategorySlug, string>();
  for (const [sortOrder, c] of CATEGORIES.entries()) {
    const view = await createCategory(createCategorySchema.parse({ ...c, sortOrder }), ctx);
    categoryIds.set(c.slug, view.id);
  }

  // The school roster, as a CSV import.
  const rosterRows: (readonly (string | number)[])[] = [
    ...[...TUTORS, ...LEARNERS].map((p) => [p.studentId, p.fullName, p.course, p.yearLevel, p.college, 'A']),
    ...PENDING.filter((p) => p.username !== 'bea.dizon' && p.username !== 'mark.javier').map((p) => [p.studentId, p.fullName, p.course, p.yearLevel, p.college, 'A']),
    ...ROSTER_ONLY,
  ];
  const csv = ['Student ID,Full Name,Course,Year Level,College,Section', ...rosterRows.map((r) => r.join(','))].join('\n');
  await importRoster(d, csv, { dryRun: false, deactivateMissing: false }, ctx);

  // Sign-ups, approved by the admin as they would be in the admin app.
  const ids = new Map<TutorKey | LearnerKey, string>();
  const signUp = async (p: Person, wantsToTutor: boolean, referralCode?: string) => {
    const input = registerSchema.parse({
      studentId: p.studentId,
      fullName: p.fullName,
      course: p.course,
      yearLevel: String(p.yearLevel),
      college: p.college,
      email: p.email ?? '',
      wantsToTutor: String(wantsToTutor),
      username: p.username,
      password: DEMO_PASSWORD,
      referralCode: referralCode ?? '',
    });
    return submitRegistration(d, input, undefined);
  };
  const approve = async (registrationId: string) => {
    const { userId } = await approveRegistration(d, registrationId, { adminId: ctx.adminId, meta: {} });
    return String(userId);
  };

  at = new Date(today.getTime() - 30 * DAY);
  for (const t of TUTORS) {
    const id = await approve((await signUp(t, true)).id);
    ids.set(t.key, id);
    const xp = deps.config.business.levelXp[t.level - 1] ?? 0;
    await User.updateOne({ _id: id }, { $set: { level: t.level, xp } });
    await updateTutorProfile(
      id,
      tutorProfileSchema.parse({ headline: t.headline, skills: t.skills, categoryIds: t.categories.map((c) => categoryIds.get(c)) }),
    );
    if ('bio' in t) await updateSelf(id, { bio: t.bio });
    accounts.push({ username: t.username, fullName: t.fullName, roles: ['learner', 'tutor'], note: `tutor, level ${t.level}` });
  }
  for (const l of LEARNERS) {
    const referrer = l.key === 'karen' ? await User.findById(ids.get('ana')).select({ referral: 1 }).lean() : null;
    const id = await approve((await signUp(l, false, referrer?.referral?.code ?? undefined)).id);
    ids.set(l.key, id);
    if ('bio' in l) await updateSelf(id, { bio: l.bio });
    accounts.push({ username: l.username, fullName: l.fullName, roles: ['learner'], note: l.key === 'karen' ? "learner, joined with Ana's referral code" : 'learner' });
  }
  const id = (key: TutorKey | LearnerKey) => ids.get(key)!;

  // GCash accounts for payouts, and Honey for the learners (paid top-ups, as the webhook credits them).
  for (const [key, number] of [['maria', '0900 000 0142'], ['jorge', '0900 000 0587']] as const) {
    const tutor = TUTORS.find((t) => t.key === key)!;
    await setCashoutAccount(d, id(key), gcashAccountSchema.parse({ number, name: tutor.fullName, password: DEMO_PASSWORD }));
  }
  for (const [key, pesos] of Object.entries(TOPUPS) as [LearnerKey, number][]) {
    const quote = quoteTopup(pesos, deps.config.business.topup);
    const now = d.now();
    const reference = `TU-${localDate(now, tz).replaceAll('-', '')}-${randomCode(6)}`;
    await withTransaction(async (session) => {
      const [payment] = await Payment.create(
        [
          {
            user: id(key),
            reference,
            pesoCentavos: quote.pesoCentavos,
            honey: quote.honey,
            status: 'honey_added',
            honeyAddedAt: now,
            expiresAt: new Date(now.getTime() + deps.config.business.topup.expiryMinutes * MINUTE),
          },
        ],
        { session },
      );
      await credit(
        session,
        {
          userId: id(key),
          type: 'topup',
          key: `topup:${reference}`,
          ref: { kind: 'payment', id: payment!._id },
          note: `GCash top-up ₱${pesos.toLocaleString('en-PH')} (${reference})`,
        },
        quote.honey,
      );
    });
  }

  // Sessions.
  const sessionIds = new Map<SessionKey, string>();
  let pictures = 0;
  for (const s of SESSIONS) {
    const view = await createSession(
      d,
      id(s.tutor),
      createSessionSchema.parse({ categoryId: categoryIds.get(s.category), title: s.title, description: s.description, skills: s.skills, priceHoney: s.priceHoney }),
    );
    sessionIds.set(s.key, view.id);
    // Pictures before the first times open, as a tutor adds them in the session editor.
    const category = CATEGORIES.find((c) => c.slug === s.category)!;
    for (let i = 0; i < PICTURES[s.key]; i++) {
      const art = await sessionArt(category.color, i + s.key.length, (i + s.key.length) % 3 === 2);
      await addSessionPicture(d, id(s.tutor), new Types.ObjectId(view.id), art);
      pictures += 1;
    }
  }
  const tutorOf = (key: SessionKey) => SESSIONS.find((s) => s.key === key)!.tutor;

  const openSlot = async (c: ClassPlan) => {
    const tutorId = id(tutorOf(c.session));
    const limit = await getSeatLimit(d, tutorId);
    const capacity = Math.min(c.capacity, c.mode === 'online' ? limit.online.maxSeats : limit.faceToFace.maxSeats);
    const [slot] = await createSlots(
      d,
      tutorId,
      new Types.ObjectId(sessionIds.get(c.session)),
      createSlotsSchema.parse({
        slots: [
          {
            startsAt: when(c.day, c.from).toISOString(),
            endsAt: when(c.day, c.to).toISOString(),
            mode: c.mode,
            venue: c.venue,
            capacity,
            topic: c.topic,
            description: c.description,
            priceHoney: c.priceHoney,
          },
        ],
      }),
    );
    return { tutorId, slotId: slot!.id };
  };
  const book = async (learner: LearnerKey, slotId: string) => (await bookSlot(d, id(learner), bookSchema.parse({ slotId }))).booking.id;

  // Classes in the past: opened, booked, taught, ended and reviewed on their own days.
  let reviews = 0;
  for (const c of PAST) {
    const startsAt = when(c.day, c.from);
    const endsAt = when(c.day, c.to);
    at = new Date(startsAt.getTime() - 4 * DAY);
    const { tutorId, slotId } = await openSlot(c);
    at = new Date(startsAt.getTime() - 2 * DAY);
    const bookings = new Map<LearnerKey, string>();
    for (const learner of c.learners) bookings.set(learner, await book(learner, slotId));
    at = new Date(startsAt.getTime() + 2 * MINUTE);
    await goLive(d, tutorId, new Types.ObjectId(slotId));
    at = new Date(endsAt.getTime() - 3 * MINUTE);
    await endLive(d, tutorId, new Types.ObjectId(slotId));
    at = new Date(endsAt.getTime() + 2 * 60 * MINUTE);
    for (const [learner, [rating, comment]] of Object.entries(c.reviews) as [LearnerKey, [number, string]][]) {
      await reviewBooking(d, id(learner), new Types.ObjectId(bookings.get(learner)), reviewSchema.parse({ rating, comment }));
      reviews += 1;
    }
  }

  // From here on, the real time.
  at = null;

  // Followers, before the classes to come open: those post to the feed and tell them.
  for (const [learner, tutor] of FOLLOWS) await followTutor(d, id(learner), new Types.ObjectId(id(tutor)), {});

  // Daniel wants to tutor too: his application waits for the admin.
  await submitTutorApplication(
    d,
    id('daniel'),
    applyTutorSchema.parse({
      headline: 'IT student who loves networking and Linux',
      skills: ['Networking', 'Linux'],
      categoryIds: [categoryIds.get('programming')],
      about: 'I help my classmates set up their laptops and home networks, and I have passed the CCNA 1 and 2 modules.',
    }),
  );

  // Maria cashes out part of her earnings; it waits for Sunday's payout.
  const wallet = await getWallet(id('maria'));
  const cashoutHoney = Math.max(deps.config.business.cashout.minHoney, Math.floor(wallet.cashable / 2));
  if (wallet.cashable >= cashoutHoney) await requestCashout(d, id('maria'), { honey: cashoutHoney });

  // Points, the shop, and what people wear.
  for (const [key, delta] of Object.entries(POINTS) as [TutorKey | LearnerKey, number][]) {
    await withTransaction((session) =>
      changePoints(session, { userId: new Types.ObjectId(id(key)), delta, reason: 'admin', key: `demo:points:${id(key)}`, note: 'Welcome points for the demo' }),
    );
  }
  const shopIds = new Map<ShopKey, string>();
  for (const [sortOrder, item] of SHOP.entries()) {
    const { key: _key, color, accent, ...fields } = item;
    const view = await createShopItem(createShopItemSchema.parse({ ...fields, sortOrder }), ctx);
    await setShopItemImage(d, new Types.ObjectId(view.id), await shopArt(item.kind, color, accent), ctx);
    shopIds.set(item.key, view.id);
  }
  for (const p of PURCHASES) {
    const { item } = await buyShopItem(d, id(p.who), new Types.ObjectId(shopIds.get(p.item)), buySchema.parse({}));
    if (p.wear) await equipItem(id(p.who), new Types.ObjectId(item.id));
  }

  // Classes to come, with their bookings, and one in Miguel's HiveCart.
  let upcomingBookings = 0;
  const upcomingSlots: string[] = [];
  for (const c of UPCOMING) {
    const { slotId } = await openSlot(c);
    upcomingSlots.push(slotId);
    for (const learner of c.learners) {
      await book(learner, slotId);
      upcomingBookings += 1;
    }
  }
  for (const [who, session, kind] of REACTIONS) await setReaction(id(who), new Types.ObjectId(sessionIds.get(session)), kind);
  const javaSlot = upcomingSlots[UPCOMING.findIndex((c) => c.session === 'java')]!;
  await addCartItem(d, id('miguel'), addCartItemSchema.parse({ slotId: javaSlot }));

  // Featured tutors on the home screen.
  await createFeatured(d, createFeaturedSchema.parse({ categoryId: categoryIds.get('programming'), tutorId: id('maria') }), ctx);
  await createFeatured(d, createFeaturedSchema.parse({ categoryId: categoryIds.get('mathematics'), tutorId: id('liza') }), ctx);

  // Chats: two learners with their tutors, and a question for support.
  const chat = async (from: TutorKey | LearnerKey, to: TutorKey | LearnerKey | 'support', lines: [TutorKey | LearnerKey, string, { topic: string; preferredTime?: string }?][]) => {
    const { conversation } = await startConversation(
      d,
      id(from),
      startConversationSchema.parse(to === 'support' ? { type: 'support' } : { type: 'direct', userId: id(to) }),
    );
    for (const [sender, body, sessionRequest] of lines) {
      await sendMessage(d, id(sender), new Types.ObjectId(conversation.id), sendMessageSchema.parse({ clientId: `demo-${randomCode(10)}`, body, sessionRequest }));
    }
  };
  await chat('ana', 'maria', [
    ['ana', "Hi Ma'am Maria! Thank you for the Python class, loops finally make sense."],
    ['maria', "You're welcome, Ana! Try the practice problems I shared and message me if you get stuck."],
    ['ana', 'Could we do a session on functions and lists next?', { topic: 'Python functions and lists', preferredTime: 'Saturday morning' }],
  ]);
  await chat('miguel', 'jorge', [
    ['miguel', 'Sir, is the Figma class okay for total beginners?'],
    ['jorge', 'Yes! Bring a laptop and make a free Figma account before class.'],
    ['miguel', 'Great, see you there.'],
  ]);
  await chat('jessa', 'support', [['jessa', 'Hello! If a tutor cancels a class I booked, do I get my Honey back?']]);

  // Three sign-ups waiting for review in the admin app.
  const pending: string[] = [];
  for (const [i, p] of PENDING.entries()) {
    const input = registerSchema.parse({
      ...p,
      yearLevel: String(p.yearLevel),
      wantsToTutor: String('wantsToTutor' in p && p.wantsToTutor),
      password: DEMO_PASSWORD,
    });
    await submitRegistration(d, input, await idCardArt(['#F7A21B', '#2D7DD2', '#2E9E6B'][i]!));
    pending.push(p.username);
  }

  await recordAudit({ actor: ctx.adminId, actorRoles: ['admin'], action: 'demo.seeded', target: { kind: 'user', id: admin!._id } });

  return {
    password: DEMO_PASSWORD,
    accounts,
    pendingSignUps: pending,
    counts: {
      categories: CATEGORIES.length,
      rosterStudents: rosterRows.length,
      accounts: accounts.length,
      sessions: SESSIONS.length,
      sessionPictures: pictures,
      follows: FOLLOWS.length,
      reactions: REACTIONS.length,
      pastClasses: PAST.length,
      reviews,
      upcomingSlots: UPCOMING.length,
      upcomingBookings,
      shopItems: SHOP.length,
      purchases: PURCHASES.length,
      chats: 3,
      pendingSignUps: pending.length,
    },
  };
}
