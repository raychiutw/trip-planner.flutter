// PROTOTYPE（#1828）：分帳 UI 原型用的假資料與粗略計算。丟棄式程式碼，不合進整合分支。
// 計算只求畫面上數字合理，不是 ADR-0016 的正式分帳核心。
// ignore_for_file: public_member_api_docs

import 'package:intl/intl.dart';

class Cur {
  const Cur(this.code, this.name, this.symbol, this.decimals, this.countries);
  final String code;
  final String name;
  final String symbol;
  final int decimals;
  final List<String> countries;
}

const curTWD = Cur('TWD', '新台幣', 'NT\$', 0, ['TW']);
const curJPY = Cur('JPY', '日圓', '¥', 0, ['JP']);
const curKRW = Cur('KRW', '韓元', '₩', 0, ['KR']);
const curEUR = Cur('EUR', '歐元', '€', 2, ['FR', 'DE', 'IT', 'ES']);
const curUSD = Cur('USD', '美元', 'US\$', 2, ['US']);
const curTHB = Cur('THB', '泰銖', '฿', 2, ['TH']);

const allCurrencies = [curTWD, curJPY, curKRW, curEUR, curUSD, curTHB];

/// 常去國家（= 幣別清單裡的國家），行程表單的國家選擇用。
const countryNames = {
  'JP': '日本',
  'KR': '韓國',
  'TW': '台灣',
  'TH': '泰國',
  'FR': '法國',
  'DE': '德國',
  'IT': '義大利',
  'ES': '西班牙',
  'US': '美國',
};

String fmt(Cur c, int minor, {bool sign = false}) {
  final value = minor / _pow10(c.decimals);
  final f = NumberFormat.decimalPatternDigits(
    locale: 'en_US',
    decimalDigits: c.decimals,
  );
  final s = '${c.symbol}${f.format(value.abs())}';
  if (!sign) return value < 0 ? '−$s' : s;
  return value > 0 ? '+$s' : (value < 0 ? '−$s' : s);
}

int _pow10(int n) => n == 0 ? 1 : (n == 1 ? 10 : 100);

class Member {
  const Member(
    this.id,
    this.name, {
    this.linked = true,
    this.me = false,
    this.shares = 1,
    this.defaultIncluded = true,
    required this.initial,
  });
  final String id;
  final String name;
  final bool linked;
  final bool me;
  final int shares;
  final bool defaultIncluded;
  final String initial;
}

const members = [
  Member('m1', '阿明', me: true, initial: '明'),
  Member('m2', '小美', initial: '美'),
  Member('m3', '大雄', initial: '雄'),
  Member('m4', '阿明的媽媽', linked: false, initial: '媽'),
  Member('m5', '小宇（小孩）', linked: false, defaultIncluded: false, initial: '宇'),
];

Member memberById(String id) => members.firstWhere((m) => m.id == id);

enum SplitMode { equal, exact, percent, shares }

const splitModeLabels = {
  SplitMode.equal: '均分',
  SplitMode.exact: '指定金額',
  SplitMode.percent: '百分比',
  SplitMode.shares: '份數',
};

enum Category { food, transport, lodging, ticket, shopping, other }

const categoryLabels = {
  Category.food: '餐飲',
  Category.transport: '交通',
  Category.lodging: '住宿',
  Category.ticket: '門票',
  Category.shopping: '購物',
  Category.other: '其他',
};

class Expense {
  const Expense({
    required this.id,
    required this.title,
    required this.cur,
    required this.amount,
    required this.payer,
    required this.participants,
    required this.date,
    required this.category,
    this.mode = SplitMode.equal,
    this.bot = false,
    this.createdBy = '阿明',
    this.updatedBy,
  });
  final String id;
  final String title;
  final Cur cur;
  final int amount;
  final String payer;
  final List<String> participants;
  final DateTime date;
  final Category category;
  final SplitMode mode;
  final bool bot;
  final String createdBy;
  final String? updatedBy;
}

class Repayment {
  const Repayment(this.from, this.to, this.cur, this.amount, this.date);
  final String from;
  final String to;
  final Cur cur;
  final int amount;
  final DateTime date;
}

final day1 = DateTime(2027, 3, 12);
final day2 = DateTime(2027, 3, 13);
final day3 = DateTime(2027, 3, 14);

final sampleExpenses = <Expense>[
  Expense(
    id: 'e1',
    title: '一蘭拉麵',
    cur: curJPY,
    amount: 4800,
    payer: 'm1',
    participants: ['m1', 'm2', 'm3', 'm4'],
    date: day1,
    category: Category.food,
    bot: true,
  ),
  Expense(
    id: 'e2',
    title: 'JR Pass 代購',
    cur: curTWD,
    amount: 9600,
    payer: 'm2',
    participants: ['m1', 'm2', 'm3', 'm4'],
    date: day1,
    category: Category.transport,
    createdBy: '小美',
  ),
  Expense(
    id: 'e3',
    title: '居酒屋續攤',
    cur: curJPY,
    amount: 12500,
    payer: 'm3',
    participants: ['m1', 'm2', 'm3'],
    date: day2,
    category: Category.food,
    createdBy: '大雄',
    updatedBy: '小美',
  ),
  Expense(
    id: 'e4',
    title: '環球影城門票',
    cur: curJPY,
    amount: 43200,
    payer: 'm1',
    participants: ['m1', 'm2', 'm3', 'm4', 'm5'],
    date: day2,
    category: Category.ticket,
    mode: SplitMode.shares,
  ),
  Expense(
    id: 'e5',
    title: '民宿三晚',
    cur: curTWD,
    amount: 18000,
    payer: 'm1',
    participants: ['m1', 'm2', 'm3', 'm4'],
    date: day3,
    category: Category.lodging,
    mode: SplitMode.exact,
  ),
];

final sampleRepayments = <Repayment>[
  Repayment('m3', 'm1', curTWD, 2000, day3),
];

/// 每人淨額（正 = 應收、負 = 應付），依幣別分開。
Map<Cur, Map<String, int>> netByCurrency(
  List<Expense> expenses,
  List<Repayment> repayments,
) {
  final out = <Cur, Map<String, int>>{};
  for (final e in expenses) {
    final m = out.putIfAbsent(e.cur, () => {});
    m[e.payer] = (m[e.payer] ?? 0) + e.amount;
    final each = e.amount ~/ e.participants.length;
    var rem = e.amount - each * e.participants.length;
    for (final p in e.participants) {
      var share = each;
      if (rem > 0) {
        share += 1;
        rem -= 1;
      }
      m[p] = (m[p] ?? 0) - share;
    }
  }
  for (final r in repayments) {
    final m = out.putIfAbsent(r.cur, () => {});
    m[r.from] = (m[r.from] ?? 0) + r.amount;
    m[r.to] = (m[r.to] ?? 0) - r.amount;
  }
  return out;
}

class Transfer {
  const Transfer(this.from, this.to, this.cur, this.amount);
  final String from;
  final String to;
  final Cur cur;
  final int amount;
}

List<Transfer> simplify(Cur cur, Map<String, int> net) {
  final creditors = net.entries.where((e) => e.value > 0).toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final debtors = net.entries.where((e) => e.value < 0).toList()
    ..sort((a, b) => a.value.compareTo(b.value));
  final c = [for (final e in creditors) [e.key, e.value]];
  final d = [for (final e in debtors) [e.key, -e.value]];
  final out = <Transfer>[];
  var i = 0, j = 0;
  while (i < c.length && j < d.length) {
    final amt = (c[i][1] as int) < (d[j][1] as int)
        ? c[i][1] as int
        : d[j][1] as int;
    if (amt > 0) out.add(Transfer(d[j][0] as String, c[i][0] as String, cur, amt));
    c[i][1] = (c[i][1] as int) - amt;
    d[j][1] = (d[j][1] as int) - amt;
    if (c[i][1] == 0) i++;
    if (d[j][1] == 0) j++;
  }
  return out;
}

/// 合併結算：JPY→TWD 匯率 0.21。
const jpyToTwd = 0.21;

Map<String, int> mergedNet(Map<Cur, Map<String, int>> byCur) {
  final out = <String, int>{};
  byCur.forEach((cur, m) {
    m.forEach((id, v) {
      final twd = cur == curJPY ? (v * jpyToTwd).round() : v;
      out[id] = (out[id] ?? 0) + twd;
    });
  });
  // 捨入差額丟給第一位，讓總和為零（原型粗略處理）。
  final sum = out.values.fold(0, (a, b) => a + b);
  if (sum != 0) out['m1'] = (out['m1'] ?? 0) - sum;
  return out;
}

int paidOf(String id, Cur cur) => sampleExpenses
    .where((e) => e.payer == id && e.cur == cur)
    .fold(0, (a, e) => a + e.amount);

int owedOf(String id, Cur cur) {
  var total = 0;
  for (final e in sampleExpenses.where((e) => e.cur == cur)) {
    if (e.participants.contains(id)) total += e.amount ~/ e.participants.length;
  }
  return total;
}

String dateLabel(DateTime d) => '${d.month}/${d.day}（${'一二三四五六日'[d.weekday - 1]}）';
