import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';

class ProfileStatsSection extends StatelessWidget {
  final int ordersCount;
  final int rejectedOrdersCount;
  final int reviewingOrdersCount;
  final int deliveringOrdersCount;
  final int deferredOrdersCount;
  final int deliveredOrdersCount;

  final double totalBalance;
  final double profits;
  final double walletBalance;

  final VoidCallback? onCalendarFilterTap;
  final VoidCallback? onMoreFilterTap;

  const ProfileStatsSection({
    super.key,
    required this.ordersCount,
    required this.rejectedOrdersCount,
    required this.reviewingOrdersCount,
    required this.deliveringOrdersCount,
    required this.deferredOrdersCount,
    required this.deliveredOrdersCount,
    required this.totalBalance,
    required this.profits,
    required this.walletBalance,
    this.onCalendarFilterTap,
    this.onMoreFilterTap,
  });

  String _formatMoney(double value) {
    final text = value.toStringAsFixed(0);
    final chars = text.split('').reversed.toList();
    final buffer = StringBuffer();

    for (int i = 0; i < chars.length; i++) {
      if (i != 0 && i % 3 == 0) {
        buffer.write(',');
      }
      buffer.write(chars[i]);
    }

    return buffer.toString().split('').reversed.join();
  }

  @override
  Widget build(BuildContext context) {
    final performanceItems = <_PerformanceStatItem>[
      _PerformanceStatItem(
        title: 'الطلبات',
        value: ordersCount.toString(),
        subtitle: 'إجمالي الطلبات',
        icon: Icons.receipt_long_rounded,
        iconColor: const Color(0xFF5B5BF7),
        softColor: const Color(0xFFEEEAFE),
      ),
      _PerformanceStatItem(
        title: 'قيد المراجعة',
        value: reviewingOrdersCount.toString(),
        subtitle: 'بانتظار التأكيد',
        icon: Icons.fact_check_rounded,
        iconColor: const Color(0xFF2563EB),
        softColor: const Color(0xFFE2EEFF),
      ),
      _PerformanceStatItem(
        title: 'قيد التوصيل',
        value: deliveringOrdersCount.toString(),
        subtitle: 'طلبات بالشحن',
        icon: Icons.local_shipping_rounded,
        iconColor: const Color(0xFF7C3AED),
        softColor: const Color(0xFFF0E8FF),
      ),
      _PerformanceStatItem(
        title: 'الطلبات الواصلة',
        value: deliveredOrdersCount.toString(),
        subtitle: 'تم تسليمها بنجاح',
        icon: Icons.inventory_2_rounded,
        iconColor: const Color(0xFF0F9D58),
        softColor: const Color(0xFFE2F7EA),
      ),
      _PerformanceStatItem(
        title: 'المؤجلة',
        value: deferredOrdersCount.toString(),
        subtitle: 'تم تأجيلها مؤقتًا',
        icon: Icons.watch_later_rounded,
        iconColor: const Color(0xFFD97706),
        softColor: const Color(0xFFFFF0DC),
      ),
      _PerformanceStatItem(
        title: 'المرفوضة',
        value: rejectedOrdersCount.toString(),
        subtitle: 'طلبات مرفوضة',
        icon: Icons.cancel_rounded,
        iconColor: const Color(0xFFDC2626),
        softColor: const Color(0xFFFFE5E5),
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFDFDFF),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(
          color: AppTheme.border.withOpacity(0.95),
        ),
        boxShadow: [
          ...AppTheme.softShadow,
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _StatsHeader(
            onCalendarFilterTap: onCalendarFilterTap,
            onMoreFilterTap: onMoreFilterTap,
          ),
          const SizedBox(height: 16),
          _MainOverviewCard(
            totalBalance: '${_formatMoney(totalBalance)} د.ع',
            profits: '${_formatMoney(profits)} د.ع',
            walletBalance: '${_formatMoney(walletBalance)} د.ع',
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.border),
            ),
            child: const Row(
              children: [
                Icon(
                  Icons.stacked_line_chart_rounded,
                  size: 18,
                  color: Colors.black87,
                ),
                SizedBox(width: 8),
                Text(
                  'تفاصيل الأداء',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: Colors.black87,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          ...performanceItems.map(
            (item) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _PerformanceStatRow(item: item),
            ),
          ),
          _BalanceStatRow(
            title: 'الرصيد الكلي',
            subtitle: 'صافي الرصيد الحالي',
            value: '${_formatMoney(totalBalance)} د.ع',
            icon: Icons.account_balance_wallet_rounded,
            iconColor: const Color(0xFF0F766E),
            softColor: const Color(0xFFD9FAF4),
          ),
          const SizedBox(height: 10),
          _BalanceStatRow(
            title: 'الأرباح',
            subtitle: 'الأرباح المتحققة',
            value: '${_formatMoney(profits)} د.ع',
            icon: Icons.trending_up_rounded,
            iconColor: const Color(0xFF15803D),
            softColor: const Color(0xFFDCFCE7),
          ),
          const SizedBox(height: 10),
          _BalanceStatRow(
            title: 'رصيد المحفظة',
            subtitle: 'الرصيد المتاح داخل المحفظة',
            value: '${_formatMoney(walletBalance)} د.ع',
            icon: Icons.wallet_rounded,
            iconColor: const Color(0xFFC27A00),
            softColor: const Color(0xFFFFF1CC),
          ),
        ],
      ),
    );
  }
}

class _StatsHeader extends StatelessWidget {
  final VoidCallback? onCalendarFilterTap;
  final VoidCallback? onMoreFilterTap;

  const _StatsHeader({
    required this.onCalendarFilterTap,
    required this.onMoreFilterTap,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      AppTheme.primary,
                      AppTheme.primary.withOpacity(0.70),
                    ],
                    begin: Alignment.topRight,
                    end: Alignment.bottomLeft,
                  ),
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [
                    BoxShadow(
                      color: AppTheme.primary.withOpacity(0.20),
                      blurRadius: 18,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.insights_rounded,
                  color: Colors.white,
                  size: 26,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'إحصائيات الحساب',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: Colors.black87,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'عرض مرتب وواضح لحالة الطلبات والأرصدة',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.8,
                        fontWeight: FontWeight.w600,
                        color: Colors.black54,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        _StatsActionButton(
          icon: Icons.calendar_month_rounded,
          onTap: onCalendarFilterTap,
        ),
        const SizedBox(width: 8),
        _StatsActionButton(
          icon: Icons.tune_rounded,
          onTap: onMoreFilterTap,
        ),
      ],
    );
  }
}

class _MainOverviewCard extends StatelessWidget {
  final String totalBalance;
  final String profits;
  final String walletBalance;

  const _MainOverviewCard({
    required this.totalBalance,
    required this.profits,
    required this.walletBalance,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            const Color(0xFFEAF0FF),
            const Color(0xFFF4F7FF),
            AppTheme.primary.withOpacity(0.08),
          ],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: AppTheme.primary.withOpacity(0.10),
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _OverviewValueBlock(
                  title: 'الرصيد الكلي',
                  value: totalBalance,
                ),
              ),
              Container(
                width: 1,
                height: 46,
                margin: const EdgeInsets.symmetric(horizontal: 12),
                color: AppTheme.border,
              ),
              Expanded(
                child: _OverviewValueBlock(
                  title: 'الأرباح',
                  value: profits,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.90),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.border),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF1CC),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: const Icon(
                    Icons.wallet_rounded,
                    color: Color(0xFFC27A00),
                    size: 21,
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'رصيد المحفظة',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.8,
                      fontWeight: FontWeight.w700,
                      color: Colors.black54,
                    ),
                  ),
                ),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      walletBalance,
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: Colors.black87,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OverviewValueBlock extends StatelessWidget {
  final String title;
  final String value;

  const _OverviewValueBlock({
    required this.title,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 12.2,
            fontWeight: FontWeight.w700,
            color: Colors.black54,
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          width: double.infinity,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(
              value,
              maxLines: 1,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                color: Colors.black87,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _StatsActionButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;

  const _StatsActionButton({
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppTheme.border),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.025),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Icon(
            icon,
            color: Colors.black87,
            size: 20,
          ),
        ),
      ),
    );
  }
}

class _PerformanceStatItem {
  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color iconColor;
  final Color softColor;

  const _PerformanceStatItem({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.iconColor,
    required this.softColor,
  });
}

class _PerformanceStatRow extends StatelessWidget {
  final _PerformanceStatItem item;

  const _PerformanceStatRow({
    required this.item,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.border.withOpacity(0.95)),
        boxShadow: [
          BoxShadow(
            color: item.iconColor.withOpacity(0.04),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: item.softColor,
              borderRadius: BorderRadius.circular(15),
            ),
            child: Icon(
              item.icon,
              color: item.iconColor,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.black87,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  item.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.black54,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            constraints: const BoxConstraints(minWidth: 62),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: item.softColor.withOpacity(0.75),
              borderRadius: BorderRadius.circular(14),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                item.value,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  color: item.iconColor,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BalanceStatRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final String value;
  final IconData icon;
  final Color iconColor;
  final Color softColor;

  const _BalanceStatRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.icon,
    required this.iconColor,
    required this.softColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.border.withOpacity(0.95)),
        boxShadow: [
          BoxShadow(
            color: iconColor.withOpacity(0.04),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: softColor,
              borderRadius: BorderRadius.circular(15),
            ),
            child: Icon(
              icon,
              color: iconColor,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.black87,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.black54,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                value,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: Colors.black87,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
