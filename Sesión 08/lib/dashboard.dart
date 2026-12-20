import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dashboard_data.dart';
import 'wallet.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key, required this.repository});
  final WalletRepository repository;
  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  late final summaries = widget.repository.watchSummary();
  Period period = Period.all;
  MovementType? type;
  DateTime anchor = DateTime.now();
  WalletSummary? previous;
  DashboardData? calculated;
  void invalidate() {
    calculated = null;
  }

  String amount(double value) => 'S/ ${value.toStringAsFixed(2)}';

  @override
  Widget build(BuildContext context) => StreamBuilder<WalletSummary>(
    stream: summaries,
    builder: (context, snapshot) {
      if (snapshot.hasError)
        return const Center(child: Text('No se pudo leer el panel'));
      if (!snapshot.hasData)
        return const Center(child: CircularProgressIndicator());
      final summary = snapshot.requireData;
      if (!identical(previous, summary)) {
        previous = summary;
        invalidate();
      }
      final data = calculated ??= DashboardCalculator.build(
        summary.all,
        DashboardFilter(period, anchor, type),
      );
      final colors = Theme.of(context).colorScheme;
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              for (final item in Period.values)
                ChoiceChip(
                  label: Text(switch (item) {
                    Period.month => 'Mes',
                    Period.year => 'Año',
                    Period.all => 'Todo',
                  }),
                  selected: item == period,
                  onSelected: (_) => setState(() {
                    period = item;
                    invalidate();
                  }),
                ),
              DropdownButton<MovementType?>(
                value: type,
                items: const [
                  DropdownMenuItem(value: null, child: Text('Ambos tipos')),
                  DropdownMenuItem(
                    value: MovementType.income,
                    child: Text('Ingresos'),
                  ),
                  DropdownMenuItem(
                    value: MovementType.expense,
                    child: Text('Egresos'),
                  ),
                ],
                onChanged: (value) => setState(() {
                  type = value;
                  invalidate();
                }),
              ),
              if (period != Period.all)
                TextButton(
                  onPressed: () async {
                    final selected = await showDatePicker(
                      context: context,
                      initialDate: anchor,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                    );
                    if (mounted && selected != null)
                      setState(() {
                        anchor = selected;
                        invalidate();
                      });
                  },
                  child: Text('${anchor.month}/${anchor.year}'),
                ),
            ],
          ),
          ListTile(
            title: Text('Saldo ${amount(data.balance)}'),
            subtitle: Text(
              'Ingresos ${amount(data.income)} · Egresos ${amount(data.expense)} · ${data.count} movimientos',
            ),
          ),
          if (data.change case final double change)
            ListTile(
              leading: Icon(
                change > 0
                    ? Icons.arrow_upward
                    : change < 0
                    ? Icons.arrow_downward
                    : Icons.remove,
              ),
              title: Text(
                'Egresos frente al mes anterior: ${change.toStringAsFixed(1)} %',
              ),
            )
          else
            const ListTile(
              title: Text('Mes anterior sin base para la comparación'),
            ),
          if (data.count == 0)
            const Center(child: Text('Sin movimientos para el filtro'))
          else ...[
            if (data.categories.isNotEmpty) ...[
              const Text('Egresos por categoría'),
              SizedBox(
                height: 170,
                child: PieChart(
                  PieChartData(
                    sections: [
                      for (final (i, category) in data.categories.indexed)
                        PieChartSectionData(
                          value: category.total,
                          color: [
                            colors.primary,
                            colors.secondary,
                            colors.tertiary,
                          ][i % 3],
                          title:
                              '${(category.total / data.expense * 100).toStringAsFixed(0)} %',
                          titleStyle: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                          ),
                          radius: 52,
                        ),
                    ],
                  ),
                ),
              ),
              for (final c in data.categories)
                Text('${c.category} · ${amount(c.total)}'),
            ],
            const SizedBox(height: 14),
            const Text('Ingresos y egresos por mes'),
            SizedBox(
              height: 180,
              child: BarChart(
                BarChartData(
                  titlesData: const FlTitlesData(show: false),
                  barGroups: [
                    for (final (i, m) in data.months.indexed)
                      BarChartGroupData(
                        x: i,
                        barRods: [
                          BarChartRodData(toY: m.income, color: colors.primary),
                          BarChartRodData(toY: m.expense, color: colors.error),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            for (final m in data.months)
              Text(
                '${m.month.month}/${m.month.year} · ${amount(m.income)} / ${amount(m.expense)}',
              ),
            const SizedBox(height: 14),
            const Text('Saldo acumulado por día'),
            SizedBox(
              height: 160,
              child: LineChart(
                LineChartData(
                  titlesData: const FlTitlesData(show: false),
                  lineBarsData: [
                    LineChartBarData(
                      color: colors.primary,
                      spots: [
                        for (final (i, value) in data.balanceHistory.indexed)
                          FlSpot(i.toDouble(), value.balance),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: data.csv()));
                if (context.mounted)
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Resumen CSV copiado.')),
                  );
              },
              child: const Text('Copiar resumen CSV'),
            ),
          ],
        ],
      );
    },
  );
}
