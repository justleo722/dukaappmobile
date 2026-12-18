import 'dart:async';
import 'package:flutter/material.dart';
import 'package:dukaapp/core/l10n/strings_en.dart';
import 'package:intl/intl.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:dukaapp/core/models/shop_config.dart';
import 'package:dukaapp/core/providers.dart';
import 'package:dukaapp/features/dashboard/data/models/dashboard_model.dart';
import 'package:dukaapp/features/dashboard/data/models/session_user_model.dart';
import 'package:dukaapp/features/dashboard/presentation/constants/dashboard_constants.dart';
import 'package:dukaapp/features/dashboard/presentation/widgets/summary_card.dart';

class SummaryCarousel extends ConsumerStatefulWidget {
  const SummaryCarousel({
    super.key,
    required this.dashboard,
    required this.sessionUser,
  });

  final DashboardModel dashboard;
  final SessionUserModel sessionUser;

  @override
  ConsumerState<SummaryCarousel> createState() => _SummaryCarouselState();
}

class _SummaryCarouselState extends ConsumerState<SummaryCarousel> {
  late final PageController _pageController;
  late List<Map<String, dynamic>> _cards;
  Timer? _autoScrollTimer;

  static const int _infiniteMultiplier = 10000;

  @override
  void initState() {
    super.initState();
    _cards = _buildCards(ref.read(shopConfigProvider).valueOrNull ?? ShopConfig.defaults, ref.read(stringsProvider));
    final initialPage = (_cards.length * (_infiniteMultiplier ~/ 2));
    _pageController = PageController(viewportFraction: 0.48, initialPage: initialPage);
    _startAutoScroll();
  }

  @override
  void didUpdateWidget(SummaryCarousel old) {
    super.didUpdateWidget(old);
    if (old.dashboard != widget.dashboard || old.sessionUser != widget.sessionUser) {
      final cfg = ref.read(shopConfigProvider).valueOrNull ?? ShopConfig.defaults;
      final s = ref.read(stringsProvider);
      setState(() => _cards = _buildCards(cfg, s));
    }
  }

  List<Map<String, dynamic>> _buildCards(ShopConfig cfg, AppStrings? s) {
    final d = widget.dashboard;
    final u = widget.sessionUser;
    final cur = d.currency;

    // Full figures with thousands separators (50,000 — not 50K).
    String money(double v) => '$cur ${NumberFormat('#,##0').format(v.round())}';
    final t = s ?? EnStrings();
    String orders(double v) => t.dashOrdersCount(v.toStringAsFixed(0));

    final cards = <Map<String, dynamic>>[];

    if (u.canSeeSales && cfg.showTodaySales) {
      cards.add({
        'title': s?.todaySales ?? 'Today Sales',
        'value': money(d.todaySales),
        'description': d.todaySales > 0 ? t.dashThisMonth(money(d.thisMonthSales)) : t.dashNoSalesToday,
        'icon': Icons.point_of_sale_rounded,
        'color': const Color(0xFF2563EB),
        'bgColor': const Color(0xFFEBF2FF),
        'route': '/sales/manage',
      });
    }

    if (u.canSeeProfitExpenses) {
      if (u.can('can_view_profit') && cfg.showTodayProfit) {
        cards.add({
          'title': s?.todayProfit ?? 'Today Profit',
          'value': money(d.todayProfit),
          'description': d.todayProfit > 0 ? t.dashThisMonth(money(d.thisMonthProfit)) : t.dashNoProfit,
          'icon': Icons.trending_up_rounded,
          'color': const Color(0xFF22C55E),
          'bgColor': const Color(0xFFE8FAF0),
          'route': '/profit-expenses',
        });
      }
      if ((u.can('can_add_expense') || u.isOwner) && cfg.showTodayExpenses) {
        cards.add({
          'title': s?.todayExpense ?? 'Today Expense',
          'value': money(d.todayExpense),
          'description': d.todayExpense > 0 ? t.dashThisMonth(money(d.thisMonthExpense)) : t.dashNoExpensesToday,
          'icon': Icons.receipt_long_rounded,
          'color': const Color(0xFFEF4444),
          'bgColor': const Color(0xFFFEE8E8),
          'route': '/profit-expenses',
        });
      }
    }

    if (u.canSeeStock && cfg.showTodayStockIn) {
      cards.add({
        'title': s?.todayStockIn ?? 'Today Stock In',
        // today_stockin is SUM(bp × quantity), i.e. a TZS value, not an item count.
        'value': money(d.todayStockin),
        'description': d.todayStockin > 0 ? t.dashThisMonth(money(d.thisMonthStockin)) : t.dashNoStockAdded,
        'icon': Icons.inventory_2_rounded,
        'color': const Color(0xFFFF7A00),
        'bgColor': const Color(0xFFFFF0E0),
        'route': '/stock/manage',
      });
    }

    if (u.canSeePurchases) {
      if (cfg.showToReceive) {
        cards.add({
          'title': s?.toReceive ?? 'To Receive',
          'value': money(d.todayCredit),
          'description': d.todayCredit > 0 ? t.dashPendingDeliveries : t.dashNoPendingReceives,
          'icon': Icons.download_rounded,
          'color': const Color(0xFF9333EA),
          'bgColor': const Color(0xFFF3E8FF),
          'route': '/purchases/orders',
        });
      }
      if (cfg.showToPay) {
        cards.add({
          'title': s?.toPay ?? 'To Pay',
          'value': money(d.todayTopay),
          'description': d.todayTopay > 0 ? t.dashPendingPayments : t.dashNoPendingPayments,
          'icon': Icons.upload_rounded,
          'color': const Color(0xFFF59E0B),
          'bgColor': const Color(0xFFFFF8E1),
          'route': '/purchases/orders',
        });
      }
    }

    if (u.canSeeSales && cfg.showOrders) {
      cards.add({
        'title': s?.todayOrders ?? 'Today Orders',
        'value': orders(d.todayOrders),
        'description': d.todayOrders > 0 ? t.dashActiveOrders : t.dashNoOrdersToday,
        'icon': Icons.shopping_bag_rounded,
        'color': const Color(0xFF3B82F6),
        'bgColor': const Color(0xFFEBF5FF),
        'route': '/sales/orders',
      });
    }

    if (cards.isEmpty) {
      cards.addAll(DashboardConstants.summaryCards);
    }

    return cards;
  }

  void _startAutoScroll() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!mounted || !_pageController.hasClients) return;
      final currentPage = _pageController.page?.round() ?? 0;
      _pageController.animateToPage(
        currentPage + 1,
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeInOut,
      );
    });
  }

  @override
  void dispose() {
    _autoScrollTimer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    // Rebuild cards when shopConfig or locale changes.
    ref.listen(shopConfigProvider, (_, next) {
      final cfg = next.valueOrNull ?? ShopConfig.defaults;
      setState(() => _cards = _buildCards(cfg, s));
      if (_pageController.hasClients && _cards.isNotEmpty) {
        final initialPage = (_cards.length * (_infiniteMultiplier ~/ 2));
        _pageController.jumpToPage(initialPage);
      }
    });
    ref.listen(localeProvider, (_, __) {
      final cfg = ref.read(shopConfigProvider).valueOrNull ?? ShopConfig.defaults;
      final newS = ref.read(stringsProvider);
      setState(() => _cards = _buildCards(cfg, newS));
    });

    if (_cards.isEmpty) return const SizedBox.shrink();

    return SizedBox(
      height: DashboardConstants.summaryCardHeight + 20,
      child: PageView.builder(
        controller: _pageController,
        itemCount: _cards.length * _infiniteMultiplier,
        itemBuilder: (context, index) {
          final card = _cards[index % _cards.length];
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: SummaryCard(
              title: card['title'],
              value: card['value'],
              description: card['description'],
              icon: card['icon'],
              color: card['color'],
              bgColor: card['bgColor'],
              onTap: () {
                final route = card['route'] as String?;
                if (route != null && context.mounted) {
                  context.push(route);
                }
              },
            ),
          );
        },
      ),
    );
  }
}
