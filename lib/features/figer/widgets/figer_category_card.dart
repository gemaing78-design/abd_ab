import 'dart:ui';
import 'package:flutter/material.dart';

class FigerCategoryCard extends StatefulWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final List<Color> colors;
  final String? imageUrl;
  final String? assetImagePath;
  final VoidCallback? onTap;

  const FigerCategoryCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.colors,
    this.imageUrl,
    this.assetImagePath,
    this.onTap,
  });

  @override
  State<FigerCategoryCard> createState() => _FigerCategoryCardState();
}

class _FigerCategoryCardState extends State<FigerCategoryCard> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    final safeColors = widget.colors.length >= 2
        ? widget.colors
        : const [Color(0xFF6D5DF6), Color(0xFF8D7BFF)];

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;

        final bool mobileTight = width <= 180 || height <= 252;
        final bool ultraTight = width <= 172 || height <= 236;

        final double radius = ultraTight ? 24 : 28;
        final double padding = ultraTight ? 12 : 14;
        final double topBoxSize = ultraTight ? 40 : 44;
        final double mediaSize = ultraTight ? 52 : 56;
        final double titleFont = ultraTight ? 13.5 : 15.2;
        final double subtitleFont = ultraTight ? 10.0 : 10.8;

        return MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.0),
          ),
          child: AnimatedScale(
            duration: const Duration(milliseconds: 140),
            scale: _isPressed ? 0.985 : 1,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(radius),
                boxShadow: [
                  BoxShadow(
                    color: safeColors.first.withOpacity(0.18),
                    blurRadius: ultraTight ? 18 : 24,
                    offset: Offset(0, ultraTight ? 8 : 12),
                  ),
                  BoxShadow(
                    color: Colors.black.withOpacity(0.06),
                    blurRadius: 14,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: widget.onTap,
                  borderRadius: BorderRadius.circular(radius),
                  splashColor: Colors.white.withOpacity(0.08),
                  highlightColor: Colors.white.withOpacity(0.03),
                  onHighlightChanged: (value) {
                    if (_isPressed != value) {
                      setState(() => _isPressed = value);
                    }
                  },
                  child: Ink(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(radius),
                      gradient: LinearGradient(
                        colors: [safeColors[0], safeColors[1]],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(radius),
                      child: Stack(
                        children: [
                          Positioned(
                            top: -34,
                            right: -28,
                            child: Container(
                              width: ultraTight ? 96 : 118,
                              height: ultraTight ? 96 : 118,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white.withOpacity(0.08),
                              ),
                            ),
                          ),
                          Positioned(
                            bottom: -38,
                            left: -26,
                            child: Container(
                              width: ultraTight ? 110 : 132,
                              height: ultraTight ? 110 : 132,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white.withOpacity(0.07),
                              ),
                            ),
                          ),
                          Positioned.fill(
                            child: Padding(
                              padding: EdgeInsets.all(padding),
                              child: Column(
                                children: [
                                  Row(
                                    children: [
                                      _ArrowActionButton(
                                        pressed: _isPressed,
                                        size: topBoxSize,
                                        iconSize: ultraTight ? 16 : 18,
                                      ),
                                      const Spacer(),
                                      _MediaBox(
                                        icon: widget.icon,
                                        imageUrl: widget.imageUrl,
                                        assetImagePath: widget.assetImagePath,
                                        size: mediaSize,
                                        radius: ultraTight ? 16 : 18,
                                      ),
                                    ],
                                  ),
                                  const Spacer(),
                                  Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        widget.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: titleFont,
                                          fontWeight: FontWeight.w800,
                                          height: 1.05,
                                          letterSpacing: -0.2,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        widget.subtitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: Colors.white.withOpacity(0.90),
                                          fontSize: subtitleFont,
                                          fontWeight: FontWeight.w500,
                                          height: 1.2,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Positioned.fill(
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(radius),
                                  border: Border.all(
                                    color: Colors.white.withOpacity(0.14),
                                    width: 1,
                                  ),
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Colors.white.withOpacity(0.08),
                                      Colors.white.withOpacity(0.02),
                                      Colors.transparent,
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MediaBox extends StatelessWidget {
  final IconData icon;
  final String? imageUrl;
  final String? assetImagePath;
  final double size;
  final double radius;

  const _MediaBox({
    required this.icon,
    required this.imageUrl,
    required this.assetImagePath,
    required this.size,
    required this.radius,
  });

  bool get _hasNetworkImage => imageUrl != null && imageUrl!.trim().isNotEmpty;
  bool get _hasAssetImage =>
      assetImagePath != null && assetImagePath!.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            color: Colors.white.withOpacity(0.14),
            border: Border.all(
              color: Colors.white.withOpacity(0.14),
            ),
          ),
          child: _buildContent(),
        ),
      ),
    );
  }

  Widget _buildContent() {
    if (_hasNetworkImage) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.network(
          imageUrl!,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _fallbackIcon(),
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            return Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    Colors.white.withOpacity(0.95),
                  ),
                ),
              ),
            );
          },
        ),
      );
    }

    if (_hasAssetImage) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.asset(
          assetImagePath!,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _fallbackIcon(),
        ),
      );
    }

    return _fallbackIcon();
  }

  Widget _fallbackIcon() {
    return Center(
      child: Icon(
        icon,
        color: Colors.white,
        size: size * 0.42,
      ),
    );
  }
}

class _ArrowActionButton extends StatelessWidget {
  final bool pressed;
  final double size;
  final double iconSize;

  const _ArrowActionButton({
    required this.pressed,
    required this.size,
    required this.iconSize,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withOpacity(pressed ? 0.22 : 0.14),
        border: Border.all(
          color: Colors.white.withOpacity(0.12),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Icon(
        Icons.arrow_forward_rounded,
        color: Colors.white,
        size: iconSize,
      ),
    );
  }
}
