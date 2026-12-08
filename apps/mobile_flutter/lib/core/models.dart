// Bundle shape: mirrors GET /api/sync/bundle (see apps/mobile/lib/sync.tsx).
import '../l10n/tr.dart';
import 'park_geo.dart';
import 'walk_grid.dart';

typedef Json = Map<String, dynamic>;

// The park's text is held as staff wrote it, in English, and read in the guest's language where the app has it (see
// l10n/strings/content.dart). The `source...` fields give the English, for anything that works from the words.
String? _t(String? text) => text == null ? null : tr(text);

/// A text field, with an empty string treated as missing (the admin saves a cleared field as '').
String? _s(Object? v) {
  final s = v as String?;
  return (s == null || s.isEmpty) ? null : s;
}
List<String> _strs(Object? v) => (v as List?)?.map((e) => e as String).where((e) => e.isNotEmpty).toList() ?? const [];
List<T> _list<T>(Object? v, T Function(Json) f) => (v as List?)?.map((e) => f(e as Json)).toList() ?? <T>[];
double? _d(Object? v) => (v as num?)?.toDouble();

class Poi {
  final String id, type;
  final String _name;

  String get name => tr(_name);
  String get sourceName => _name;
  final String? _description;
  String? get description => _t(_description);
  final String? mapZone, color, icon, image, heroImage, openingHours;
  final double lat, lng;
  final List<String> images;
  Poi.fromJson(Json j)
      : id = j['id'] as String,
        type = j['type'] as String,
        _name = j['name'] as String,
        _description = _s(j['description']),
        mapZone = _s(j['mapZone']),
        color = _s(j['color']),
        icon = _s(j['icon']),
        image = _s(j['image']),
        heroImage = _s(j['heroImage']),
        openingHours = _s(j['openingHours']),
        lat = _d(j['lat']) ?? 0,
        lng = _d(j['lng']) ?? 0,
        images = _strs(j['images']);
}

/// A kind of facility on the map (toilets, first aid ... or one the park added), as set in the admin.
class FacilityCategory {
  final String key, label, emoji;
  final String? color;
  final bool visible;
  final int sortOrder;
  FacilityCategory.fromJson(Json j)
      : key = j['key'] as String,
        label = _s(j['label']) ?? (j['key'] as String),
        emoji = _s(j['emoji']) ?? '📍',
        color = _s(j['color']),
        visible = j['visible'] as bool? ?? true,
        sortOrder = (j['sortOrder'] as num?)?.toInt() ?? 0;
}

class MapConfig {
  final String markerColor, markerStyle;
  final String? mapImageUrl, popupAnimation;
  final double? initialZoom, maxZoom, centerLat, centerLng;
  MapConfig.fromJson(Json j)
      : markerColor = _s(j['markerColor']) ?? '#8a1f31',
        markerStyle = _s(j['markerStyle']) ?? 'pin',
        mapImageUrl = _s(j['mapImageUrl']),
        popupAnimation = _s(j['popupAnimation']),
        initialZoom = _d(j['initialZoom']),
        maxZoom = _d(j['maxZoom']),
        centerLat = _d(j['centerLat']),
        centerLng = _d(j['centerLng']);
}

class ParkMap {
  final String id, name;
  final String? imageUrl, bgColor;
  final bool isDefault;

  /// The footpaths and roads the admin's map editor found on the picture; directions follow them. Null when none were found.
  final WalkGrid? walkGrid;

  /// Where the picture really is on the ground, from the landmarks staff marked in the admin. Null until they have.
  final ParkGeo? geo;
  ParkMap.fromJson(Json j)
      : id = j['id'] as String,
        name = j['name'] as String,
        imageUrl = _s(j['imageUrl']),
        bgColor = _s(j['bgColor']),
        isDefault = j['isDefault'] == true,
        walkGrid = WalkGrid.fromJson(j['walkGrid']),
        geo = ParkGeo.fromJson(j['geoCalibration']);
}

class Branding {
  final String appName, tagline, primary, accent;
  final String font;
  final String? logoUrl, iconUrl, splashType, splashMediaUrl, seasonOpens;
  Branding.fromJson(Json j)
      : appName = _s(j['appName']) ?? 'Kynren',
        tagline = _s(j['tagline']) ?? '',
        primary = _s(j['primary']) ?? '',
        accent = _s(j['accent']) ?? '',
        font = _s(j['font']) ?? 'system',
        logoUrl = _s(j['logoUrl']),
        iconUrl = _s(j['iconUrl']),
        splashType = _s(j['splashType']),
        splashMediaUrl = _s(j['splashMediaUrl']),
        seasonOpens = _s(j['seasonOpens']);
}

/// A clip on a show's page: where it is, a still from it and its caption.
class ShowVideo {
  final String url;
  final String? poster, _title;
  String? get title => _t(_title);
  ShowVideo.fromJson(Json j)
      : url = j['url'] as String,
        poster = _s(j['poster']),
        _title = _s(j['title']);
}

class Attraction {
  final String id, slug, category;
  final String _name, _synopsis;
  String get name => _name; // a show's name is the same in every language
  String get synopsis => tr(_synopsis);
  String get sourceName => _name;
  String get sourceText => '$_name ${_tagline ?? ''} $_synopsis';
  /// The park section it is listed under, when it has no pin of its own (see core/sections.dart).
  final String? insidePoiId;

  /// Where it is on the map: its own pin, else its section's.
  String? get placeId => poiId ?? insidePoiId;
  final String? _tagline, _sensoryNotes, _loudMoments;
  String? get tagline => _t(_tagline);
  String? get sensoryNotes => _t(_sensoryNotes);
  String? get loudMoments => _t(_loudMoments);
  final String? heroImage, poiId;
  /// How intense it is (calm, lively or loud; null when the park has not said) and when its loud moments come.
  final String? sensoryLevel;
  final int durationMins, sortOrder;
  final List<String> images;
  final List<ShowVideo> videos;
  final bool wheelchairAccessible, hasAudioDescription, hasCaptioning, hasBSL;
  /// Under cover or indoors: still fine in the rain.
  final bool covered;
  Attraction.fromJson(Json j)
      : id = j['id'] as String,
        slug = j['slug'] as String,
        _name = j['name'] as String,
        category = _s(j['category']) ?? 'OTHER',
        _synopsis = _s(j['synopsis']) ?? '',
        _tagline = _s(j['tagline']),
        heroImage = _s(j['heroImage']),
        poiId = _s(j['poiId']),
        insidePoiId = _s(j['insidePoiId']),
        _sensoryNotes = _s(j['sensoryNotes']),
        sensoryLevel = const {'calm', 'lively', 'loud'}.contains(j['sensoryLevel']) ? j['sensoryLevel'] as String : null,
        _loudMoments = _s(j['loudMoments']),
        covered = j['covered'] == true,
        durationMins = (j['durationMins'] as num?)?.toInt() ?? 0,
        sortOrder = (j['sortOrder'] as num?)?.toInt() ?? 0,
        images = _strs(j['images']),
        videos = [for (final v in (j['videos'] as List?) ?? const []) if (v is Map && _s(v['url']) != null) ShowVideo.fromJson(Map<String, dynamic>.from(v))],
        wheelchairAccessible = j['wheelchairAccessible'] == true,
        hasAudioDescription = j['hasAudioDescription'] == true,
        hasCaptioning = j['hasCaptioning'] == true,
        hasBSL = j['hasBSL'] == true;
}

class Session {
  final String id, attractionId, startTime, endTime, status;
  final String? revisedStart, note;
  /// How full it is, as staff on the gate see it: gates-open, filling or few-left. Null when nothing is said.
  final String? crowd;
  final String _attractionName;
  String get attractionName => _attractionName; // not translated, as Attraction.name
  final String attractionSlug, attractionCategory;

  /// An overlapping show: it can run alongside any other, so picking it is never a clash.
  final bool canOverlap;
  Session({
    required this.id,
    required this.attractionId,
    required this.startTime,
    required this.endTime,
    required this.status,
    required this.revisedStart,
    required this.note,
    this.crowd,
    required String attractionName,
    required this.attractionSlug,
    required this.attractionCategory,
    this.canOverlap = false,
  })  // the field is private so the getter can translate it
      // ignore: prefer_initializing_formals
      : _attractionName = attractionName;
  factory Session.fromJson(Json j) {
    final a = (j['attraction'] as Json?) ?? const {};
    return Session(
      id: j['id'] as String,
      attractionId: j['attractionId'] as String,
      startTime: j['startTime'] as String,
      endTime: j['endTime'] as String,
      status: _s(j['status']) ?? 'SCHEDULED',
      revisedStart: _s(j['revisedStart']),
      note: _s(j['note']),
      crowd: _s(j['crowd']),
      attractionName: _s(a['name']) ?? '',
      attractionSlug: _s(a['slug']) ?? '',
      attractionCategory: _s(a['category']) ?? 'OTHER',
      canOverlap: a['canOverlap'] == true,
    );
  }
  Session patched({String? id, required String status, String? revisedStart, String? note, String? crowd}) => Session(
        id: id ?? this.id,
        attractionId: attractionId,
        startTime: startTime,
        endTime: endTime,
        status: status,
        revisedStart: revisedStart,
        note: note,
        crowd: crowd,
        attractionName: _attractionName,
        attractionSlug: attractionSlug,
        attractionCategory: attractionCategory,
        canOverlap: canOverlap,
      );
  Json toJson() => {
        'id': id,
        'attractionId': attractionId,
        'startTime': startTime,
        'endTime': endTime,
        'status': status,
        'revisedStart': revisedStart,
        'note': note,
        'crowd': crowd,
        'attraction': {'id': attractionId, 'slug': attractionSlug, 'name': _attractionName, 'category': attractionCategory, 'canOverlap': canOverlap},
      };
}

class MenuItem {
  final String id;
  final String _name;
  String get name => tr(_name);
  String get sourceName => _name;
  final String? _description;
  String? get description => _t(_description);
  String? get sourceDescription => _description;

  /// The dish's picture, when staff have added one.
  final String? image;
  final int priceCents;
  final List<String> dietaryTags;
  MenuItem.fromJson(Json j)
      : id = j['id'] as String,
        _name = j['name'] as String,
        _description = _s(j['description']),
        image = _s(j['image']),
        priceCents = (j['priceCents'] as num?)?.toInt() ?? 0,
        dietaryTags = _strs(j['dietaryTags']);
}

class Restaurant {
  final String id, slug;
  final String _name;
  String get name => tr(_name);
  String get sourceName => _name;
  /// The park section it is listed under, when it has no pin of its own (see core/sections.dart).
  final String? insidePoiId;

  /// Where it is on the map: its own pin, else its section's.
  String? get placeId => poiId ?? insidePoiId;
  final String? _cuisine, _description;
  String? get cuisine => _t(_cuisine);
  String? get description => _t(_description);
  String? get sourceCuisine => _cuisine;
  String get sourceText => '$_name ${_cuisine ?? ''} ${_description ?? ''}';
  final String? openingHours, heroImage, poiId;

  /// A short clip for the top of its page; the photo is its still.
  final String? heroVideo;
  final bool? clickCollect;
  final List<String> images;
  final List<MenuItem> menuItems;
  Restaurant.fromJson(Json j)
      : id = j['id'] as String,
        slug = j['slug'] as String,
        _name = j['name'] as String,
        _cuisine = _s(j['cuisine']),
        _description = _s(j['description']),
        openingHours = _s(j['openingHours']),
        heroImage = _s(j['heroImage']),
        heroVideo = _s(j['heroVideo']),
        poiId = _s(j['poiId']),
        insidePoiId = _s(j['insidePoiId']),
        clickCollect = j['clickCollect'] as bool?,
        images = _strs(j['images']),
        menuItems = _list(j['menuItems'], MenuItem.fromJson);
}

class ShopItem {
  final String id;
  final String _name;
  String get name => tr(_name);
  String get sourceName => _name;
  final String? _description;
  String? get description => _t(_description);
  String? get sourceDescription => _description;
  final String? image;
  final int priceCents;

  /// False when the shop has marked it out of stock.
  final bool available;

  /// What tells this price from the product's others ("Adult", "Child"), when the shop lists one product at several prices.
  final String? variant;
  ShopItem.fromJson(Json j)
      : id = j['id'] as String,
        _name = j['name'] as String,
        _description = _s(j['description']),
        image = _s(j['image']),
        priceCents = (j['priceCents'] as num?)?.toInt() ?? 0,
        available = j['available'] as bool? ?? true,
        variant = _variantName(j['variants']);
}

/// The first variant's name, from a list like [{"name": "Adult"}]. Anything else (the data also holds an empty {}) is none.
String? _variantName(Object? v) {
  if (v is! List || v.isEmpty || v.first is! Map) return null;
  return _s((v.first as Map)['name']);
}

class Shop {
  final String id, slug;
  final String _name;
  String get name => tr(_name);
  String get sourceName => _name;
  /// The park section it is listed under, when it has no pin of its own (see core/sections.dart).
  final String? insidePoiId;

  /// Where it is on the map: its own pin, else its section's.
  String? get placeId => poiId ?? insidePoiId;
  final String? _category, _description;
  String? get category => _t(_category);
  String? get description => _t(_description);
  String? get sourceCategory => _category;
  String get sourceText => '$_name ${_category ?? ''} ${_description ?? ''}';
  final String? openingHours, heroImage, poiId;
  final List<String> images;
  final List<ShopItem> items;
  Shop.fromJson(Json j)
      : id = j['id'] as String,
        slug = j['slug'] as String,
        _name = j['name'] as String,
        _category = _s(j['category']),
        _description = _s(j['description']),
        openingHours = _s(j['openingHours']),
        heroImage = _s(j['heroImage']),
        poiId = _s(j['poiId']),
        insidePoiId = _s(j['insidePoiId']),
        images = _strs(j['images']),
        items = _list(j['items'], ShopItem.fromJson);
}

class ContentPage {
  final String id, slug;
  final String _title, _body;
  String get title => tr(_title);
  String get body => tr(_body);
  final String? category;
  ContentPage.fromJson(Json j)
      : id = j['id'] as String,
        slug = j['slug'] as String,
        _title = j['title'] as String,
        _body = _s(j['body']) ?? '',
        category = _s(j['category']);
}

class Announcement {
  final String id, createdAt;
  final String _title, _body;
  String get title => tr(_title);
  String get body => tr(_body);
  final String? sentAt, startAt, endAt;
  Announcement.fromJson(Json j)
      : id = j['id'] as String,
        _title = j['title'] as String,
        _body = _s(j['body']) ?? '',
        createdAt = _s(j['createdAt']) ?? '',
        sentAt = _s(j['sentAt']),
        startAt = _s(j['startAt']),
        endAt = _s(j['endAt']);

  /// Is it live right now (sent and inside its active window)?
  bool isDue(DateTime now) {
    if (sentAt == null) return false;
    if (startAt != null && DateTime.parse(startAt!).isAfter(now)) return false;
    if (endAt != null && DateTime.parse(endAt!).isBefore(now)) return false;
    return true;
  }

  DateTime get when => DateTime.parse(sentAt ?? createdAt);
}

class WalkthroughStep {
  final String id, screen, position;
  final String _title, _body;
  String get title => tr(_title);
  String get body => tr(_body);
  final int order;
  WalkthroughStep.fromJson(Json j)
      : id = j['id'] as String,
        screen = _s(j['screen']) ?? 'index',
        position = _s(j['position']) ?? 'center',
        _title = _s(j['title']) ?? '',
        _body = _s(j['body']) ?? '',
        order = (j['order'] as num?)?.toInt() ?? 0;
}

class ManagedImageConfig {
  final String? imageUrl, imageUrlDark;
  final String fit, position, fade, animation;
  ManagedImageConfig.fromJson(Json j)
      : imageUrl = _s(j['imageUrl']),
        imageUrlDark = _s(j['imageUrlDark']),
        fit = _s(j['fit']) ?? 'cover',
        position = _s(j['position']) ?? 'center',
        fade = _s(j['fade']) ?? 'none',
        animation = _s(j['animation']) ?? 'none';
}

class HomeSection {
  final String key;
  final bool visible;
  HomeSection.fromJson(Json j)
      : key = j['key'] as String,
        visible = j['visible'] != false;
}

class HomeConfig {
  final String heroType;
  final String? heroMediaUrl, tagline, greeting, greetingSub, primaryColor, accentColor;
  final List<HomeSection> sections;
  HomeConfig.fromJson(Json j)
      : heroType = _s(j['heroType']) ?? 'none',
        heroMediaUrl = _s(j['heroMediaUrl']),
        tagline = _s(j['tagline']),
        greeting = _s(j['greeting']),
        greetingSub = _s(j['greetingSub']),
        primaryColor = _s(j['primaryColor']),
        accentColor = _s(j['accentColor']),
        sections = _list(j['sections'], HomeSection.fromJson);
}

class TicketType {
  final String id, category;
  final String _name;
  String get name => tr(_name);
  final int priceCents;
  final String? _description;
  String? get description => _t(_description);
  TicketType.fromJson(Json j)
      : id = j['id'] as String,
        _name = j['name'] as String,
        category = _s(j['category']) ?? '',
        priceCents = (j['priceCents'] as num?)?.toInt() ?? 0,
        _description = _s(j['description']);
}

class Bundle {
  final String date;
  final List<Attraction> attractions;
  final List<Poi> pois;
  final List<FacilityCategory> facilityCategories;
  final List<Restaurant> restaurants;
  final List<Shop> shops;
  final List<TicketType> ticketTypes;
  final List<ContentPage> content;
  final List<Announcement> announcements;
  final List<Session> sessions;
  final String? nextProgramDate;
  final List<WalkthroughStep> walkthrough;
  final MapConfig? mapConfig;
  final ParkMap? defaultMap;
  final Branding? branding;
  final HomeConfig? home;
  final Map<String, ManagedImageConfig> images;
  final GuestInfo guest;
  final Passport? passport;

  Bundle({
    required this.date,
    required this.attractions,
    required this.pois,
    this.facilityCategories = const [],
    required this.restaurants,
    required this.shops,
    required this.ticketTypes,
    required this.content,
    required this.announcements,
    required this.sessions,
    required this.nextProgramDate,
    required this.walkthrough,
    required this.mapConfig,
    required this.defaultMap,
    required this.branding,
    required this.home,
    required this.images,
    this.guest = const GuestInfo(),
    this.passport,
  });

  factory Bundle.fromJson(Json j) => Bundle(
        date: _s(j['date']) ?? '',
        attractions: _list(j['attractions'], Attraction.fromJson),
        pois: _list(j['pois'], Poi.fromJson),
        facilityCategories: _list(j['facilityCategories'], FacilityCategory.fromJson),
        restaurants: _list(j['restaurants'], Restaurant.fromJson),
        shops: _list(j['shops'], Shop.fromJson),
        ticketTypes: _list(j['ticketTypes'], TicketType.fromJson),
        content: _list(j['content'], ContentPage.fromJson),
        announcements: _list(j['announcements'], Announcement.fromJson),
        sessions: _list(j['sessions'], Session.fromJson),
        nextProgramDate: _s(j['nextProgramDate']),
        walkthrough: _list(j['walkthrough'], WalkthroughStep.fromJson),
        mapConfig: j['mapConfig'] == null ? null : MapConfig.fromJson(j['mapConfig'] as Json),
        defaultMap: j['defaultMap'] == null ? null : ParkMap.fromJson(j['defaultMap'] as Json),
        branding: j['branding'] == null ? null : Branding.fromJson(j['branding'] as Json),
        home: j['home'] == null ? null : HomeConfig.fromJson(j['home'] as Json),
        images: ((j['images'] as Json?) ?? const {}).map((k, v) => MapEntry(k, ManagedImageConfig.fromJson(v as Json))),
        guest: j['guest'] is Json ? GuestInfo.fromJson(j['guest'] as Json) : const GuestInfo(),
        passport: j['passport'] is Json ? Passport.fromJson(j['passport'] as Json) : null,
      );

  Bundle withSessions(List<Session> next) => Bundle(
        date: date,
        attractions: attractions,
        pois: pois,
        facilityCategories: facilityCategories,
        restaurants: restaurants,
        shops: shops,
        ticketTypes: ticketTypes,
        content: content,
        announcements: announcements,
        sessions: next,
        nextProgramDate: nextProgramDate,
        walkthrough: walkthrough,
        mapConfig: mapConfig,
        defaultMap: defaultMap,
        branding: branding,
        home: home,
        images: images,
        guest: guest,
        passport: passport,
      );
}

/// What staff set for the guest features: the number to call for help, and a line under it.
class GuestInfo {
  final String? helpPhone, helpText;
  const GuestInfo({this.helpPhone, this.helpText});
  GuestInfo.fromJson(Json j)
      : helpPhone = _s(j['helpPhone']),
        helpText = _s(j['helpText']);
}

/// One stamp of the passport. Its code is not here, only a hash of it, so a scanned poster can be checked offline.
class PassportStamp {
  final String id, name, emoji, hash;
  final String? clue, poiId;
  PassportStamp.fromJson(Json j)
      : id = j['id'] as String,
        name = _s(j['name']) ?? '',
        emoji = _s(j['emoji']) ?? '⭐',
        hash = _s(j['hash']) ?? '',
        clue = _s(j['clue']),
        poiId = _s(j['poiId']);
}

/// The Storied Lands passport, when the park has it on: its stamps and what collecting them all earns.
class Passport {
  final String _title;

  /// The park's name for it; the standard one is shown in the guest's language.
  String get title => tr(_title);
  final String? reward;
  final List<PassportStamp> stamps;
  Passport.fromJson(Json j)
      : _title = _s(j['title']) ?? 'Storied Lands passport',
        reward = _s(j['reward']),
        stamps = _list(j['stamps'], PassportStamp.fromJson);
}
