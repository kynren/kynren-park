/**
 * What a content snapshot holds, and how each table is put back.
 *
 * Content is everything staff build for the app: attractions, the weekly programme, the map and its pins, food, shops,
 * tickets types, the home screen, branding, app images, pages, walkthrough cards. Guest data (accounts, plans,
 * favourites, orders, tickets, linked Smeetz orders), staff accounts and permissions, the day's live show sessions
 * (delays and cancellations), announcements, health checks and the Smeetz mirror are never in a snapshot, and a restore
 * never touches them.
 *
 * Two ways to put a table back:
 * - replace: delete every row, then insert the snapshot's rows. Only for tables nothing outside the snapshot points at.
 * - merge:   for tables guest data points at. Rows in the snapshot are inserted or overwritten in place (same id, so a
 *            guest's favourite or order still finds its attraction or dish). A row that is not in the snapshot is
 *            deleted, unless guest data still points at it: then it is hidden instead (`hide`), so nothing of the
 *            guest's is lost. Unique columns (`uniques`) are moved out of the way first, so two rows can swap a slug or
 *            a pin.
 *
 * The list is in insert order: a table comes after the tables it points at. Deleting runs the other way round.
 */
export interface ContentTable {
  /** Postgres table, the same as the Prisma model name. */
  name: string;
  /** What staff call it. */
  label: string;
  pk: string;
  mode: 'replace' | 'merge';
  /** merge: guest-data columns that point at this table. */
  guestRefs?: { table: string; column: string }[];
  /** merge: the column and value that hide a row the app should no longer show. */
  hide?: { column: string; value: boolean };
  /** merge: unique columns other than the key. Nullable ones are cleared, the others get a temporary value. */
  uniques?: { column: string; nullable: boolean }[];
  /** Columns that name a row for people, the first one present wins. */
  title: string[];
}

export const CONTENT_TABLES: ContentTable[] = [
  { name: 'FacilityCategory', label: 'Facility categories', pk: 'key', mode: 'replace', title: ['label', 'key'] },
  { name: 'ParkMap', label: 'Park maps', pk: 'id', mode: 'replace', title: ['name'] },
  { name: 'MapConfig', label: 'Map settings', pk: 'id', mode: 'replace', title: [] },
  { name: 'Branding', label: 'Branding', pk: 'id', mode: 'replace', title: ['appName'] },
  { name: 'WalkthroughConfig', label: 'Walkthrough on/off', pk: 'id', mode: 'replace', title: [] },
  { name: 'PointOfInterest', label: 'Map pins', pk: 'id', mode: 'replace', title: ['name'] },
  { name: 'WalkEdge', label: 'Walking times', pk: 'id', mode: 'replace', title: [] },
  { name: 'ShuttleRoute', label: 'Shuttle routes', pk: 'id', mode: 'replace', title: ['name'] },
  { name: 'ShuttleStop', label: 'Shuttle stops', pk: 'id', mode: 'replace', title: ['name'] },
  {
    name: 'Attraction', label: 'Attractions and shows', pk: 'id', mode: 'merge', title: ['name', 'slug'],
    // a show's dated sessions (and the guests' plans built on them) hang off the attraction
    guestRefs: [{ table: 'ShowSession', column: 'attractionId' }, { table: 'Favorite', column: 'attractionId' }, { table: 'AttractionSeen', column: 'attractionId' }],
    hide: { column: 'active', value: false },
    uniques: [{ column: 'slug', nullable: false }, { column: 'poiId', nullable: true }],
  },
  { name: 'WeeklySession', label: 'Weekly programme', pk: 'id', mode: 'replace', title: [] },
  { name: 'SpecialDay', label: 'Special days', pk: 'date', mode: 'replace', title: ['label', 'date'] },
  { name: 'DaySlot', label: 'Special day shows', pk: 'id', mode: 'replace', title: [] },
  {
    name: 'Restaurant', label: 'Restaurants', pk: 'id', mode: 'merge', title: ['name', 'slug'],
    guestRefs: [{ table: 'Order', column: 'restaurantId' }],
    hide: { column: 'active', value: false },
    uniques: [{ column: 'slug', nullable: false }, { column: 'poiId', nullable: true }],
  },
  {
    name: 'MenuItem', label: 'Menu items', pk: 'id', mode: 'merge', title: ['name'],
    guestRefs: [{ table: 'OrderItem', column: 'menuItemId' }],
    hide: { column: 'available', value: false },
  },
  { name: 'Shop', label: 'Shops', pk: 'id', mode: 'replace', title: ['name', 'slug'] },
  { name: 'ShopItem', label: 'Shop products', pk: 'id', mode: 'replace', title: ['name'] },
  {
    name: 'TicketType', label: 'Ticket types', pk: 'id', mode: 'merge', title: ['name'],
    guestRefs: [{ table: 'Ticket', column: 'ticketTypeId' }],
    hide: { column: 'onSale', value: false },
  },
  { name: 'NotificationTemplate', label: 'Notification templates', pk: 'id', mode: 'replace', title: ['name'] },
  { name: 'ContentPage', label: 'Info pages', pk: 'id', mode: 'replace', title: ['title', 'slug'] },
  { name: 'WalkthroughStep', label: 'Walkthrough cards', pk: 'id', mode: 'replace', title: ['title'] },
  { name: 'ManagedImage', label: 'App images', pk: 'key', mode: 'replace', title: ['key'] },
  { name: 'HomeScreen', label: 'Home screens', pk: 'id', mode: 'replace', title: ['name'] },
  { name: 'PassportStamp', label: 'Passport stamps', pk: 'id', mode: 'replace', title: ['name'] },
];

export const CONTENT_TABLE_NAMES = CONTENT_TABLES.map((t) => t.name);

/** Quotes a table or column name that comes from this file or from the database's own column list. */
export function ident(name: string): string {
  if (!/^[A-Za-z_][A-Za-z0-9_]*$/.test(name)) throw new Error(`unexpected name ${JSON.stringify(name)}`);
  return `"${name}"`;
}
