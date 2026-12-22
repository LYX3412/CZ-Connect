// Label centres on assets/campus_map.webp, measured from the top left.
// These are positions on the annotated campus map, not GPS coordinates.
const campusMapWidth = 880.0;
const campusMapHeight = 1440.0;

class CampusPlace {
  const CampusPlace(
    this.name,
    double left,
    double top, [
    this.aliases = const [],
  ]) : x = left / campusMapWidth,
       y = top / campusMapHeight;

  final String name;
  final double x, y;
  final List<String> aliases;

  Iterable<String> get terms => [name, ...aliases];
}

const campusPlaces = [
  CampusPlace('校实习工厂', 482, 82, ['实习工厂', '校办实习工厂', '实习厂']),
  CampusPlace('北体育场', 155, 139, ['北操场', '北运动场']),
  CampusPlace('足球基地', 337, 287, ['足球场']),
  CampusPlace('实训楼六号楼', 491, 255, ['六号实训楼', '第六实训楼', '实训六号楼']),
  CampusPlace('实训楼七号楼', 640, 253, ['七号实训楼', '第七实训楼', '实训七号楼']),
  CampusPlace('致新楼', 552, 374, ['第五教学楼', '五号教学楼', '致新楼五号楼']),
  CampusPlace('致学楼', 553, 438, ['第四教学楼', '四号教学楼', '致学楼四号楼']),
  CampusPlace('德馨楼', 681, 511, ['德馨']),
  CampusPlace('东门', 762, 454, ['东校门']),
  CampusPlace('西门', 33, 429, ['西校门']),
  CampusPlace('校报告厅', 287, 476, ['报告厅']),
  CampusPlace('行政楼', 381, 550, ['校行政楼', '行政办公楼']),
  CampusPlace('邮政代收点', 124, 584, ['邮政点', '校内邮政']),
  CampusPlace('校心理活动中心', 120, 625, ['心理活动中心', '心理咨询中心', '心理中心']),
  CampusPlace('图书馆', 431, 628, ['图书馆大楼', '校图书馆']),
  CampusPlace('食堂', 285, 646, ['校内食堂', '学生食堂', '餐厅']),
  CampusPlace('超市美食街', 121, 680, ['美食街', '校内超市']),
  CampusPlace('艺馨楼', 683, 628, ['艺馨']),
  CampusPlace('致真楼', 529, 666, ['第一教学楼', '一号教学楼', '致真楼一号楼']),
  CampusPlace('至善楼', 533, 735, ['第二教学楼', '二号教学楼', '至善楼二号楼']),
  CampusPlace('第一体育场', 640, 929, ['第一田径场', '第一运动场', '一号操场', '一田']),
  CampusPlace('体育馆', 789, 1054, ['校体育馆']),
  CampusPlace('女浴室', 241, 1052, ['女生浴室', '女浴池']),
  CampusPlace('男浴室', 315, 1053, ['男生浴室', '男浴池']),
  CampusPlace('校就业基地与服务中心', 250, 1143, ['就业服务中心', '就业基地与服务中心', '校就业基地']),
  CampusPlace('一号宿舍楼', 260, 813, ['一号宿舍', '一舍', '宿一']),
  CampusPlace('二号宿舍楼', 260, 873, ['二号宿舍', '二舍', '宿二']),
  CampusPlace('三号宿舍楼', 259, 932, ['三号宿舍', '三舍', '宿三']),
  CampusPlace('四号宿舍楼', 258, 983, ['四号宿舍', '四舍', '宿四']),
  CampusPlace('五号宿舍楼', 103, 798, ['五号宿舍', '五舍', '宿五']),
  CampusPlace('六号宿舍楼', 107, 848, ['六号宿舍', '六舍', '宿六']),
  CampusPlace('七号宿舍楼', 109, 894, ['七号宿舍', '七舍', '宿七']),
  CampusPlace('八号宿舍楼', 112, 952, ['八号宿舍', '八舍', '宿八']),
  CampusPlace('九号宿舍楼', 112, 1010, ['九号宿舍', '九舍', '宿九']),
  CampusPlace('十号宿舍楼', 110, 1074, ['十号宿舍', '十舍', '宿十']),
  CampusPlace('十一号宿舍楼', 116, 1141, ['十一号宿舍', '十一舍', '宿十一']),
  CampusPlace('十二号宿舍楼', 121, 1192, ['十二号宿舍', '十二舍', '宿十二']),
  CampusPlace('十三号宿舍楼', 431, 843, ['十三号宿舍', '十三舍', '宿十三']),
  CampusPlace('十四号宿舍楼', 429, 893, ['十四号宿舍', '十四舍', '宿十四']),
];

String _numberToChinese(int number) => const [
  '',
  '一',
  '二',
  '三',
  '四',
  '五',
  '六',
  '七',
  '八',
  '九',
  '十',
  '十一',
  '十二',
  '十三',
  '十四',
][number];

String _normalize(String text) => text
    .replaceAllMapped(
      RegExp('[０-９Ａ-Ｚａ-ｚ]'),
      (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0xfee0),
    )
    .replaceAll(RegExp(r'[\s\-－—_·]'), '')
    .replaceAllMapped(
      RegExp(r'(?<!\d)(1[0-4]|[1-9])(?=号)'),
      (m) => _numberToChinese(int.parse(m[0]!)),
    )
    .replaceAllMapped(
      RegExp(r'(?<!\d)[1-8](?!\d)'),
      (m) => _numberToChinese(int.parse(m[0]!)),
    );

final _roomNumber = RegExp(r'^[A-Za-z]{0,3}\d{2,4}[A-Za-z]?(?:教室|室)?$');

// Only a complete building name (or alias) and an optional room number
// can trigger a jump. A unique substring is still just a suggestion.
CampusPlace? matchCampusRoom(String room) {
  final query = _normalize(room);
  for (final place in campusPlaces) {
    for (final term in place.terms) {
      if (query == term ||
          (query.startsWith(term) &&
              _roomNumber.hasMatch(query.substring(term.length)))) {
        return place;
      }
    }
  }
  return null;
}

List<CampusPlace> searchCampusPlaces(String text) {
  final query = _normalize(text);
  if (query.isEmpty) return campusPlaces;
  final exact = matchCampusRoom(text);
  if (exact != null) return [exact];
  // A room code alone doesn't identify a building on the map. Only the
  // teaching buildings are useful candidates.
  if (_roomNumber.hasMatch(query)) {
    return campusPlaces
        .where((p) => p.aliases.any((alias) => alias.contains('教学楼')))
        .toList();
  }
  return [
    for (final place in campusPlaces)
      if (place.terms.any(
        (term) => term.contains(query) || query.contains(term),
      ))
        place,
  ];
}
