import 'wallet.dart';

enum Period { month, year, all }

class DashboardFilter {
  const DashboardFilter(this.period, this.anchor, [this.type]);
  final Period period;
  final DateTime anchor;
  final MovementType? type;
  bool contains(Movement movement) {
    final date = movement.date;
    return (type == null || movement.type == type) &&
        switch (period) {
          Period.all => true,
          Period.year => date.year == anchor.year,
          Period.month =>
            date.year == anchor.year && date.month == anchor.month,
        };
  }
}

typedef CategoryTotal = ({String category, double total});
typedef MonthlyTotal = ({DateTime month, double income, double expense});
typedef DailyBalance = ({DateTime day, double balance});

class DashboardData {
  const DashboardData({
    required this.income,
    required this.expense,
    required this.count,
    required this.categories,
    required this.months,
    required this.balanceHistory,
    required this.change,
  });
  final double income, expense;
  final int count;
  final List<CategoryTotal> categories;
  final List<MonthlyTotal> months;
  final List<DailyBalance> balanceHistory;
  final double? change;
  double get balance => income - expense;

  String csv() {
    final lines = ['categoria,total'];
    for (final value in categories) {
      final name = value.category;
      final escaped = RegExp(r'^\s*[=+@-]|^[\t\r\n]').hasMatch(name)
          ? "'$name"
          : name;
      final quoted = escaped.replaceAll('"', '""');
      lines.add('"$quoted",${value.total.toStringAsFixed(2)}');
    }
    return lines.join('\n');
  }
}

class DashboardCalculator {
  static DashboardData build(Iterable<Movement> items, DashboardFilter filter) {
    final active = items.where((m) => m.deletedAt == null);
    final categories = <String, double>{};
    final months = <int, (double, double)>{};
    final days = <int, double>{};
    var income = 0.0, expense = 0.0, previous = 0.0, current = 0.0, count = 0;
    final prior = DateTime(filter.anchor.year, filter.anchor.month - 1);
    final priorKey = prior.year * 100 + prior.month;
    final currentKey = filter.anchor.year * 100 + filter.anchor.month;
    for (final m in active) {
      final isIncome = m.type == MovementType.income;
      final month = m.date.year * 100 + m.date.month;
      if (!isIncome && month == priorKey) previous += m.amount;
      if (!isIncome && month == currentKey) current += m.amount;
      if (filter.type != null && filter.type != m.type) continue;
      if (filter.period == Period.month && month != currentKey) continue;
      if (filter.period == Period.year && month ~/ 100 != filter.anchor.year)
        continue;
      count++;
      if (isIncome) {
        income += m.amount;
      } else {
        expense += m.amount;
        categories.update(
          m.category,
          (total) => total + m.amount,
          ifAbsent: () => m.amount,
        );
      }
      final (monthIncome, monthExpense) = months[month] ?? (0.0, 0.0);
      months[month] = isIncome
          ? (monthIncome + m.amount, monthExpense)
          : (monthIncome, monthExpense + m.amount);
      final day = month * 100 + m.date.day;
      final signed = isIncome ? m.amount : -m.amount;
      days.update(day, (balance) => balance + signed, ifAbsent: () => signed);
    }
    final categoryStats =
        categories.entries
            .map((e) => (category: e.key, total: e.value))
            .toList()
          ..sort((a, b) => b.total.compareTo(a.total));
    final monthStats =
        months.entries
            .map(
              (e) => (
                month: DateTime(e.key ~/ 100, e.key % 100),
                income: e.value.$1,
                expense: e.value.$2,
              ),
            )
            .toList()
          ..sort((a, b) => a.month.compareTo(b.month));
    var balance = 0.0;
    final orderedDays = days.keys.toList()..sort();
    final daily = [
      for (final day in orderedDays)
        (
          day: DateTime(day ~/ 10000, day ~/ 100 % 100, day % 100),
          balance: balance += days[day]!,
        ),
    ];
    return DashboardData(
      income: income,
      expense: expense,
      count: count,
      categories: List.unmodifiable(categoryStats),
      months: List.unmodifiable(monthStats),
      balanceHistory: List.unmodifiable(daily),
      change: previous == 0 ? null : (current - previous) / previous * 100,
    );
  }
}
