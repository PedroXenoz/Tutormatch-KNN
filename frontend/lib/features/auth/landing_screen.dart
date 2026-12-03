import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:video_player/video_player.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_mode_toggle.dart';
import '../../core/widgets/smooth_wheel_scroll_controller.dart';
import 'landing_intro_storage.dart';

class LandingScreen extends StatefulWidget {
  const LandingScreen({super.key});

  @override
  State<LandingScreen> createState() => _LandingScreenState();
}

class _LandingScreenState extends State<LandingScreen> {
  final _scrollController = SmoothWheelScrollController();
  final _aboutKey = GlobalKey();
  final _servicesKey = GlobalKey();
  final _matchKey = GlobalKey();
  final _stepsKey = GlobalKey();
  final _footerKey = GlobalKey();
  final _revealedSections = <GlobalKey>{};
  bool _showEntrance = false;

  List<GlobalKey> get _sectionKeys => [
    _aboutKey,
    _servicesKey,
    _matchKey,
    _stepsKey,
    _footerKey,
  ];

  @override
  void initState() {
    super.initState();
    _showEntrance = claimLandingIntroPlayback();
    _scrollController.addListener(_revealVisibleSections);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _revealVisibleSections();
    });
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_revealVisibleSections)
      ..dispose();
    super.dispose();
  }

  void _revealVisibleSections() {
    if (!mounted) return;
    final viewportHeight = MediaQuery.sizeOf(context).height;
    var changed = false;
    for (final key in _sectionKeys) {
      final renderObject = key.currentContext?.findRenderObject();
      if (renderObject is! RenderBox || !renderObject.hasSize) continue;
      final top = renderObject.localToGlobal(Offset.zero).dy;
      if (top < viewportHeight * 0.88 && top + renderObject.size.height > 0) {
        changed = _revealedSections.add(key) || changed;
      }
    }
    if (changed) setState(() {});
  }

  void _scrollTo(GlobalKey key) {
    final target = key.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 550),
      curve: Curves.easeInOutCubic,
      alignment: 0.12,
    );
  }

  void _openIntroVideo() {
    showDialog<void>(
      context: context,
      barrierColor: context.appPalette.ink.withValues(alpha: 0.82),
      builder: (context) => const _IntroVideoDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final compact = width < 900;
        final horizontalPadding = width < 600
            ? 24.0
            : width < 1100
            ? 48.0
            : 80.0;
        final heroHeight = MediaQuery.sizeOf(context).height
            .clamp(680.0, 900.0)
            .toDouble();

        return Scaffold(
          backgroundColor: context.appPalette.cream,
          body: Stack(
            children: [
              SingleChildScrollView(
                controller: _scrollController,
                child: Column(
                  children: [
                    _HeroSection(
                      height: heroHeight,
                      compact: compact,
                      horizontalPadding: horizontalPadding,
                      heroAnimationKey: _showEntrance,
                      onSectionTap: _scrollTo,
                      aboutKey: _aboutKey,
                      servicesKey: _servicesKey,
                      matchKey: _matchKey,
                      stepsKey: _stepsKey,
                      onWatchVideo: _openIntroVideo,
                    ),
                    _RevealSection(
                      visible: _revealedSections.contains(_aboutKey),
                      child: Container(
                        key: _aboutKey,
                        child: _AboutSection(
                          horizontalPadding: horizontalPadding,
                        ),
                      ),
                    ),
                    _RevealSection(
                      visible: _revealedSections.contains(_servicesKey),
                      child: Container(
                        key: _servicesKey,
                        child: _ServicesSection(
                          horizontalPadding: horizontalPadding,
                        ),
                      ),
                    ),
                    _RevealSection(
                      visible: _revealedSections.contains(_matchKey),
                      child: Container(
                        key: _matchKey,
                        child: _TutorialSection(
                          horizontalPadding: horizontalPadding,
                          onWatchVideo: _openIntroVideo,
                        ),
                      ),
                    ),
                    _RevealSection(
                      visible: _revealedSections.contains(_stepsKey),
                      child: Container(
                        key: _stepsKey,
                        child: _StepsSection(
                          horizontalPadding: horizontalPadding,
                        ),
                      ),
                    ),
                    _RevealSection(
                      visible: _revealedSections.contains(_footerKey),
                      child: Container(
                        key: _footerKey,
                        child: _LandingFooter(
                          horizontalPadding: horizontalPadding,
                          onSectionTap: _scrollTo,
                          aboutKey: _aboutKey,
                          servicesKey: _servicesKey,
                          matchKey: _matchKey,
                          stepsKey: _stepsKey,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  bottom: false,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: context.appPalette.cream.withValues(alpha: 0.88),
                      border: Border(
                        bottom: BorderSide(
                          color: context.appPalette.creamBorder.withValues(
                            alpha: 0.75,
                          ),
                        ),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: context.appPalette.ink.withValues(alpha: 0.04),
                          blurRadius: 16,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        horizontalPadding,
                        6,
                        horizontalPadding,
                        6,
                      ),
                      child: _LandingNavigation(
                        compact: compact,
                        onSectionTap: _scrollTo,
                        aboutKey: _aboutKey,
                        servicesKey: _servicesKey,
                        matchKey: _matchKey,
                        stepsKey: _stepsKey,
                      ),
                    ),
                  ),
                ),
              ),
              if (_showEntrance)
                _EntranceVideo(
                  key: ValueKey(compact),
                  asset: compact
                      ? 'assets/videos/tutormatch-splash-mobile.mp4'
                      : 'assets/videos/tutormatch-splash.mp4',
                  onDismiss: () {
                    if (mounted) setState(() => _showEntrance = false);
                  },
                ),
            ],
          ),
        );
      },
    );
  }
}

class _HeroSection extends StatelessWidget {
  const _HeroSection({
    required this.height,
    required this.compact,
    required this.horizontalPadding,
    required this.heroAnimationKey,
    required this.onSectionTap,
    required this.aboutKey,
    required this.servicesKey,
    required this.matchKey,
    required this.stepsKey,
    required this.onWatchVideo,
  });

  final double height;
  final bool compact;
  final double horizontalPadding;
  final bool heroAnimationKey;
  final ValueChanged<GlobalKey> onSectionTap;
  final GlobalKey aboutKey;
  final GlobalKey servicesKey;
  final GlobalKey matchKey;
  final GlobalKey stepsKey;
  final VoidCallback onWatchVideo;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [context.appPalette.cream, context.appPalette.creamSoft],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const _HeroBackgroundVideo(),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    context.appPalette.cream.withValues(alpha: 0.98),
                    context.appPalette.cream.withValues(alpha: 0.92),
                    context.appPalette.cream.withValues(
                      alpha: compact ? 0.58 : 0.3,
                    ),
                    context.appPalette.cream.withValues(alpha: 0.04),
                  ],
                  stops: const [0, 0.34, 0.66, 1],
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              height: 190,
              width: double.infinity,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      context.appPalette.cream.withValues(alpha: 0.82),
                      context.appPalette.cream.withValues(alpha: 0.34),
                      context.appPalette.cream.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              height: 190,
              width: double.infinity,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      context.appPalette.cream.withValues(alpha: 0.9),
                      context.appPalette.cream.withValues(alpha: 0.4),
                      context.appPalette.cream.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                horizontalPadding,
                22,
                horizontalPadding,
                42,
              ),
              child: Column(
                children: [
                  const SizedBox(height: 48),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: TweenAnimationBuilder<double>(
                        key: ValueKey(heroAnimationKey),
                        tween: Tween(begin: 0, end: 1),
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 720),
                        curve: Curves.easeOutCubic,
                        builder: (context, progress, child) => Opacity(
                          opacity: progress,
                          child: Transform.translate(
                            offset: Offset(0, 18 * (1 - progress)),
                            child: child,
                          ),
                        ),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 720),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const _Eyebrow('TUTORMATCH A.I.  ·  CABADBARAN'),
                              const SizedBox(height: 20),
                              Text.rich(
                                TextSpan(
                                  children: [
                                    const TextSpan(text: 'Find the Tutor\n'),
                                    TextSpan(
                                      text: 'You Need.',
                                      style: const TextStyle(
                                        color: AppColors.orange,
                                        fontFamily: 'InstrumentSerif',
                                        fontStyle: FontStyle.italic,
                                        fontWeight: FontWeight.w400,
                                      ),
                                    ),
                                  ],
                                ),
                                style: TextStyle(
                                  color: context.appPalette.ink,
                                  fontSize: compact ? 54 : 82,
                                  height: 0.98,
                                  letterSpacing: compact ? -2.2 : -4.0,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 22),
                              ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 550,
                                ),
                                child: Text(
                                  'Find a local tutor who fits your subject, budget, distance, and availability.',
                                  style: TextStyle(
                                    color: context.appPalette.muted,
                                    fontSize: 18,
                                    height: 1.65,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 32),
                              Text(
                                'New to TutorMatch? See how it works.',
                                style: Theme.of(context).textTheme.bodyMedium
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 8),
                              TextButton.icon(
                                onPressed: onWatchVideo,
                                icon: const Icon(
                                  Icons.play_circle_outline_rounded,
                                ),
                                label: const Text('Watch How It Works'),
                                style: TextButton.styleFrom(
                                  foregroundColor: context.appPalette.ink,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 10,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.keyboard_double_arrow_down_rounded,
                          size: 18,
                          color: AppColors.orange,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'A better match starts here',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroBackgroundVideo extends StatefulWidget {
  const _HeroBackgroundVideo();

  @override
  State<_HeroBackgroundVideo> createState() => _HeroBackgroundVideoState();
}

class _HeroBackgroundVideoState extends State<_HeroBackgroundVideo> {
  late final VideoPlayerController _controller;
  bool _ready = false;
  bool _unavailable = false;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.asset(
      'assets/videos/creative_studio_video.mp4',
    )..addListener(_onVideoChanged);
    _initialize();
  }

  Future<void> _initialize() async {
    try {
      await _controller.initialize();
      await _controller.setLooping(true);
      await _controller.setVolume(0);
      await _controller.setPlaybackSpeed(0.7);
      if (!mounted) return;
      setState(() => _ready = true);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      await _controller.play();
    } on PlatformException catch (error) {
      debugPrint('Could not load landing background video: $error');
      _setUnavailable();
    } on FlutterError catch (error) {
      debugPrint('Could not initialize landing background video: $error');
      _setUnavailable();
    }
  }

  void _onVideoChanged() {
    if (_controller.value.hasError) {
      debugPrint(
        'Landing background video failed: '
        '${_controller.value.errorDescription}',
      );
      _setUnavailable();
    }
  }

  void _setUnavailable() {
    if (_unavailable) return;
    _unavailable = true;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_onVideoChanged)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready || _unavailable) {
      return const SizedBox.expand();
    }
    final size = _controller.value.size;
    return ClipRect(
      child: ExcludeSemantics(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            width: size.width,
            height: size.height,
            child: VideoPlayer(_controller),
          ),
        ),
      ),
    );
  }
}

class _LandingNavigation extends StatelessWidget {
  const _LandingNavigation({
    required this.compact,
    required this.onSectionTap,
    required this.aboutKey,
    required this.servicesKey,
    required this.matchKey,
    required this.stepsKey,
  });

  final bool compact;
  final ValueChanged<GlobalKey> onSectionTap;
  final GlobalKey aboutKey;
  final GlobalKey servicesKey;
  final GlobalKey matchKey;
  final GlobalKey stepsKey;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const _BrandWordmark(),
        const Spacer(),
        if (!compact) ...[
          _NavLink(label: 'About Us', onPressed: () => onSectionTap(aboutKey)),
          _NavLink(
            label: 'Services',
            onPressed: () => onSectionTap(servicesKey),
          ),
          _NavLink(label: 'Tutorial', onPressed: () => onSectionTap(matchKey)),
          _NavLink(
            label: 'How It Works',
            onPressed: () => onSectionTap(stepsKey),
          ),
          const ThemeModeToggleButton(compact: true),
          const SizedBox(width: 18),
          TextButton(
            onPressed: () => context.go('/login'),
            child: const Text('Log In'),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: () => context.go('/signup'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(104, 44),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              side: BorderSide(color: context.appPalette.ink),
            ),
            child: const Text('Sign Up  →'),
          ),
        ] else ...[
          const ThemeModeToggleButton(compact: true),
          TextButton(
            onPressed: () => context.go('/login'),
            child: const Text('Log In'),
          ),
          IconButton(
            tooltip: 'Open navigation menu',
            onPressed: () => _showMenu(context),
            icon: const Icon(Icons.menu_rounded),
            color: context.appPalette.ink,
          ),
        ],
      ],
    );
  }

  void _showMenu(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.appPalette.creamSoft,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SheetLink(
                label: 'About Us',
                onPressed: () => _select(sheetContext, aboutKey),
              ),
              _SheetLink(
                label: 'Services',
                onPressed: () => _select(sheetContext, servicesKey),
              ),
              _SheetLink(
                label: 'Tutorial',
                onPressed: () => _select(sheetContext, matchKey),
              ),
              _SheetLink(
                label: 'How It Works',
                onPressed: () => _select(sheetContext, stepsKey),
              ),
              const Divider(height: 28),
              FilledButton(
                onPressed: () {
                  Navigator.pop(sheetContext);
                  context.go('/signup');
                },
                child: const Text('Sign Up'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _select(BuildContext context, GlobalKey key) {
    Navigator.pop(context);
    onSectionTap(key);
  }
}

class _NavLink extends StatelessWidget {
  const _NavLink({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: context.appPalette.ink,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      ),
      child: Text(label),
    );
  }
}

class _SheetLink extends StatelessWidget {
  const _SheetLink({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        alignment: Alignment.centerLeft,
        foregroundColor: context.appPalette.ink,
        padding: const EdgeInsets.symmetric(vertical: 14),
      ),
      child: Text(label, style: const TextStyle(fontSize: 16)),
    );
  }
}

class _BrandWordmark extends StatelessWidget {
  const _BrandWordmark();

  @override
  Widget build(BuildContext context) {
    return RichText(
      text: TextSpan(
        style: TextStyle(
          color: context.appPalette.ink,
          fontSize: 24,
          fontWeight: FontWeight.w800,
          letterSpacing: -1,
        ),
        children: [
          TextSpan(text: 'TutorMatch'),
          TextSpan(
            text: '.',
            style: TextStyle(color: AppColors.orange),
          ),
        ],
      ),
    );
  }
}

class _AboutSection extends StatelessWidget {
  const _AboutSection({required this.horizontalPadding});

  final double horizontalPadding;

  @override
  Widget build(BuildContext context) {
    return _SectionFrame(
      color: context.appPalette.cream,
      horizontalPadding: horizontalPadding,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stacked = constraints.maxWidth < 800;
          final intro = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _Eyebrow('ABOUT US'),
              const SizedBox(height: 16),
              const _SectionTitle(
                firstLine: 'Built for learners',
                accentLine: 'in Cabadbaran.',
              ),
            ],
          );
          final details = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'TutorMatch A.I. is a local tutoring platform that helps students find the right tutor without the guesswork. We look at subject, budget, distance, and availability, then rank the best matches for you.',
                style: TextStyle(
                  color: context.appPalette.muted,
                  fontSize: 17,
                  height: 1.7,
                ),
              ),
              const SizedBox(height: 26),
              const Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  _ValueChip(
                    icon: Icons.menu_book_outlined,
                    label: 'Subject-first',
                  ),
                  _ValueChip(icon: Icons.location_on_outlined, label: 'Local'),
                  _ValueChip(icon: Icons.schedule_rounded, label: 'Flexible'),
                ],
              ),
            ],
          );
          if (stacked) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [intro, const SizedBox(height: 28), details],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(flex: 9, child: intro),
              const SizedBox(width: 52),
              Expanded(flex: 11, child: details),
            ],
          );
        },
      ),
    );
  }
}

class _ServicesSection extends StatelessWidget {
  const _ServicesSection({required this.horizontalPadding});

  final double horizontalPadding;

  @override
  Widget build(BuildContext context) {
    return _SectionFrame(
      color: context.appPalette.creamSoft,
      horizontalPadding: horizontalPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Eyebrow('SERVICES'),
          const SizedBox(height: 16),
          const _SectionTitle(
            firstLine: 'Everything you need to',
            accentLine: 'find your match.',
          ),
          const SizedBox(height: 42),
          LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 760;
              const cards = [
                _FeatureCard(
                  icon: Icons.auto_awesome_rounded,
                  title: 'Smart Matching',
                  body: 'Ranked tutor suggestions based on subject, budget, distance, and availability.',
                ),
                _FeatureCard(
                  icon: Icons.verified_user_outlined,
                  title: 'Verified Accounts',
                  body: 'Email-verified students and tutors, with secure sessions and password recovery.',
                ),
                _FeatureCard(
                  icon: Icons.event_available_outlined,
                  title: 'Flexible Learning',
                  body: 'Compare schedules and send a request only when the fit feels right.',
                ),
              ];
              if (compact) {
                return Column(
                  children: [
                    for (var index = 0; index < cards.length; index++) ...[
                      cards[index],
                      if (index != cards.length - 1) const SizedBox(height: 14),
                    ],
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var index = 0; index < cards.length; index++) ...[
                    Expanded(child: cards[index]),
                    if (index != cards.length - 1) const SizedBox(width: 16),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _TutorialSection extends StatelessWidget {
  const _TutorialSection({
    required this.horizontalPadding,
    required this.onWatchVideo,
  });

  final double horizontalPadding;
  final VoidCallback onWatchVideo;

  @override
  Widget build(BuildContext context) {
    return _SectionFrame(
      color: context.appPalette.cream,
      horizontalPadding: horizontalPadding,
      verticalPadding: 34,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 46),
        decoration: BoxDecoration(
          color: context.appPalette.ink,
          borderRadius: BorderRadius.circular(34),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stacked = constraints.maxWidth < 760;
            final intro = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _Eyebrow('TUTORIAL VIDEO'),
                const SizedBox(height: 16),
                const _SectionTitle(
                  firstLine: 'See how TutorMatch',
                  accentLine: 'works.',
                  light: true,
                ),
                const SizedBox(height: 20),
                Text(
                  'Watch a quick walkthrough of how students and tutors connect.',
                  style: TextStyle(
                    color: context.appPalette.cream.withValues(alpha: 0.72),
                    fontSize: 15,
                    height: 1.65,
                  ),
                ),
              ],
            );
            final video = _TutorialVideoCard(onPressed: onWatchVideo);
            if (stacked) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [intro, const SizedBox(height: 26), video],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(flex: 8, child: intro),
                const SizedBox(width: 48),
                Expanded(flex: 12, child: video),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TutorialVideoCard extends StatelessWidget {
  const _TutorialVideoCard({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(26);
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: Material(
        color: const Color(0xFF271C18),
        borderRadius: borderRadius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          borderRadius: borderRadius,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              border: Border.all(
                color: AppColors.orange.withValues(alpha: 0.32),
              ),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF4A2C22), Color(0xFF171514)],
              ),
            ),
            child: Stack(
              children: [
                Positioned(
                  top: -54,
                  right: -24,
                  child: Container(
                    width: 170,
                    height: 170,
                    decoration: BoxDecoration(
                      color: AppColors.orange.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Positioned(
                  left: -52,
                  bottom: -96,
                  child: Container(
                    width: 190,
                    height: 190,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.035),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Positioned(
                  top: 20,
                  left: 20,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                    ),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.auto_awesome_rounded,
                            color: AppColors.orange,
                            size: 14,
                          ),
                          SizedBox(width: 7),
                          Text(
                            'TUTORMATCH A.I.',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Center(
                  child: Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.orange.withValues(alpha: 0.3),
                          blurRadius: 24,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.play_arrow_rounded,
                      color: AppColors.orange,
                      size: 38,
                    ),
                  ),
                ),
                const Positioned(
                  left: 22,
                  right: 22,
                  bottom: 20,
                  child: Text(
                    'A quick guide to getting started',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StepsSection extends StatelessWidget {
  const _StepsSection({required this.horizontalPadding});

  final double horizontalPadding;

  @override
  Widget build(BuildContext context) {
    return _SectionFrame(
      color: context.appPalette.creamSoft,
      horizontalPadding: horizontalPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Eyebrow('HOW IT WORKS'),
          const SizedBox(height: 16),
          const _SectionTitle(
            firstLine: 'From hello to',
            accentLine: 'first lesson.',
          ),
          const SizedBox(height: 42),
          LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 760;
              const steps = [
                _StepCard(
                  number: '01',
                  title: 'Create your profile',
                  body: 'Sign up as a student or tutor, then verify your email to keep the community secure.',
                ),
                _StepCard(
                  number: '02',
                  title: 'See ranked matches',
                  body: 'Filter by subject, budget, distance, and availability to narrow the list.',
                ),
                _StepCard(
                  number: '03',
                  title: 'Connect and learn',
                  body: 'Send a request, review the profile, and start learning with the right fit.',
                ),
              ];
              if (compact) {
                return Column(
                  children: [
                    for (var index = 0; index < steps.length; index++) ...[
                      steps[index],
                      if (index != steps.length - 1) const SizedBox(height: 14),
                    ],
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var index = 0; index < steps.length; index++) ...[
                    Expanded(child: steps[index]),
                    if (index != steps.length - 1) const SizedBox(width: 16),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _LandingFooter extends StatelessWidget {
  const _LandingFooter({
    required this.horizontalPadding,
    required this.onSectionTap,
    required this.aboutKey,
    required this.servicesKey,
    required this.matchKey,
    required this.stepsKey,
  });

  final double horizontalPadding;
  final ValueChanged<GlobalKey> onSectionTap;
  final GlobalKey aboutKey;
  final GlobalKey servicesKey;
  final GlobalKey matchKey;
  final GlobalKey stepsKey;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: context.appPalette.cream,
      padding: EdgeInsets.fromLTRB(
        horizontalPadding,
        24,
        horizontalPadding,
        34,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1160),
          child: Column(
            children: [
              const Divider(),
              const SizedBox(height: 18),
              LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 650;
                  final links = Wrap(
                    alignment: compact
                        ? WrapAlignment.center
                        : WrapAlignment.end,
                    spacing: 4,
                    children: [
                      _FooterLink(
                        label: 'About Us',
                        onPressed: () => onSectionTap(aboutKey),
                      ),
                      _FooterLink(
                        label: 'Services',
                        onPressed: () => onSectionTap(servicesKey),
                      ),
                      _FooterLink(
                        label: 'Tutorial',
                        onPressed: () => onSectionTap(matchKey),
                      ),
                      _FooterLink(
                        label: 'How It Works',
                        onPressed: () => onSectionTap(stepsKey),
                      ),
                    ],
                  );
                  if (compact) {
                    return Column(
                      children: [
                        const _BrandWordmark(),
                        const SizedBox(height: 10),
                        links,
                      ],
                    );
                  }
                  return Row(
                    children: [const _BrandWordmark(), const Spacer(), links],
                  );
                },
              ),
              const SizedBox(height: 14),
              Text(
                'A better match starts here.',
                style: TextStyle(color: context.appPalette.muted, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FooterLink extends StatelessWidget {
  const _FooterLink({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: context.appPalette.muted,
        textStyle: const TextStyle(fontSize: 12),
      ),
      child: Text(label),
    );
  }
}

class _SectionFrame extends StatelessWidget {
  const _SectionFrame({
    required this.color,
    required this.horizontalPadding,
    required this.child,
    this.verticalPadding = 88,
  });

  final Color color;
  final double horizontalPadding;
  final Widget child;
  final double verticalPadding;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: color,
      padding: EdgeInsets.symmetric(
        horizontal: horizontalPadding,
        vertical: verticalPadding,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1160),
          child: child,
        ),
      ),
    );
  }
}

class _RevealSection extends StatelessWidget {
  const _RevealSection({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 520);
    return AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: duration,
      curve: Curves.easeOutCubic,
      child: AnimatedSlide(
        offset: visible ? Offset.zero : const Offset(0, 0.045),
        duration: duration,
        curve: Curves.easeOutCubic,
        child: child,
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.firstLine,
    required this.accentLine,
    this.light = false,
  });

  final String firstLine;
  final String accentLine;
  final bool light;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: '$firstLine\n'),
          TextSpan(
            text: accentLine,
            style: const TextStyle(
              color: AppColors.orange,
              fontFamily: 'InstrumentSerif',
              fontStyle: FontStyle.italic,
              fontWeight: FontWeight.w400,
            ),
          ),
        ],
      ),
      style: TextStyle(
        color: light ? context.appPalette.cream : context.appPalette.ink,
        fontSize: 44,
        height: 1.04,
        letterSpacing: -1.7,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

class _Eyebrow extends StatelessWidget {
  const _Eyebrow(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: const TextStyle(
        color: AppColors.orange,
        fontSize: 11,
        letterSpacing: 2,
        fontWeight: FontWeight.w800,
      ),
    );
  }
}

class _ValueChip extends StatelessWidget {
  const _ValueChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Chip(
      avatar: Icon(icon, size: 17, color: AppColors.orange),
      label: Text(label),
      side: BorderSide(color: context.appPalette.creamBorder),
      backgroundColor: context.appPalette.creamSoft,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
    );
  }
}

class _FeatureCard extends StatefulWidget {
  const _FeatureCard({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  State<_FeatureCard> createState() => _FeatureCardState();
}

class _FeatureCardState extends State<_FeatureCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        transform: Matrix4.translationValues(0, _hovered ? -4 : 0, 0),
        constraints: const BoxConstraints(minHeight: 225),
        padding: const EdgeInsets.all(26),
        decoration: BoxDecoration(
          color: context.appPalette.cream,
          border: Border.all(
            color: _hovered
                ? AppColors.orange.withValues(alpha: 0.4)
                : context.appPalette.creamBorder,
          ),
          borderRadius: BorderRadius.circular(26),
          boxShadow: _hovered
              ? [
                  BoxShadow(
                    color: AppColors.orange.withValues(alpha: 0.12),
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                ]
              : const [],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AppColors.orange.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(widget.icon, color: AppColors.orange, size: 23),
            ),
            const SizedBox(height: 20),
            Text(
              widget.title,
              style: TextStyle(
                color: context.appPalette.ink,
                fontSize: 19,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              widget.body,
              style: TextStyle(
                color: context.appPalette.muted,
                fontSize: 14,
                height: 1.6,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StepCard extends StatefulWidget {
  const _StepCard({
    required this.number,
    required this.title,
    required this.body,
  });

  final String number;
  final String title;
  final String body;

  @override
  State<_StepCard> createState() => _StepCardState();
}

class _StepCardState extends State<_StepCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        transform: Matrix4.translationValues(0, _hovered ? -4 : 0, 0),
        constraints: const BoxConstraints(minHeight: 215),
        padding: const EdgeInsets.all(26),
        decoration: BoxDecoration(
          color: context.appPalette.cream,
          border: Border.all(
            color: _hovered
                ? AppColors.orange.withValues(alpha: 0.4)
                : context.appPalette.creamBorder,
          ),
          borderRadius: BorderRadius.circular(26),
          boxShadow: _hovered
              ? [
                  BoxShadow(
                    color: AppColors.orange.withValues(alpha: 0.12),
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                ]
              : const [],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.number,
              style: const TextStyle(
                color: AppColors.orange,
                fontSize: 14,
                letterSpacing: 2,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 22),
            Text(
              widget.title,
              style: TextStyle(
                color: context.appPalette.ink,
                fontSize: 19,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              widget.body,
              style: TextStyle(
                color: context.appPalette.muted,
                fontSize: 14,
                height: 1.6,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EntranceVideo extends StatefulWidget {
  const _EntranceVideo({
    required this.asset,
    required this.onDismiss,
    super.key,
  });

  final String asset;
  final VoidCallback onDismiss;

  @override
  State<_EntranceVideo> createState() => _EntranceVideoState();
}

class _EntranceVideoState extends State<_EntranceVideo> {
  late final VideoPlayerController _controller;
  Timer? _timeout;
  bool _ready = false;
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.asset(widget.asset);
    _controller.addListener(_onVideoChanged);
    _timeout = Timer(const Duration(seconds: 8), _dismiss);
    _initialize();
  }

  Future<void> _initialize() async {
    try {
      await _controller.initialize();
      await _controller.setVolume(0);
      if (!mounted) return;
      setState(() => _ready = true);
      await _controller.play();
    } on PlatformException catch (error) {
      debugPrint('Could not load landing splash video: $error');
      _dismiss();
    } on FlutterError catch (error) {
      debugPrint('Could not load landing splash asset: $error');
      _dismiss();
    }
  }

  void _onVideoChanged() {
    if (_controller.value.isCompleted) _dismiss();
  }

  void _dismiss() {
    if (!_visible) return;
    _visible = false;
    _timeout?.cancel();
    if (mounted) {
      setState(() {});
      Future<void>.delayed(const Duration(milliseconds: 450), () {
        if (mounted) widget.onDismiss();
      });
    } else {
      widget.onDismiss();
    }
  }

  @override
  void dispose() {
    _timeout?.cancel();
    _controller
      ..removeListener(_onVideoChanged)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: _visible ? 1 : 0,
      duration: const Duration(milliseconds: 420),
      child: IgnorePointer(
        ignoring: !_visible,
        child: ColoredBox(
          color: context.appPalette.cream,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_ready)
                Center(
                  child: AspectRatio(
                    aspectRatio: _controller.value.aspectRatio,
                    child: VideoPlayer(_controller),
                  ),
                )
              else
                const Center(
                  child: CircularProgressIndicator(color: AppColors.orange),
                ),
              Positioned(
                top: MediaQuery.paddingOf(context).top + 12,
                right: 16,
                child: TextButton.icon(
                  onPressed: _dismiss,
                  icon: const Icon(Icons.close_rounded),
                  label: const Text('Skip intro'),
                  style: TextButton.styleFrom(
                    foregroundColor: context.appPalette.ink,
                    backgroundColor: context.appPalette.creamSoft,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IntroVideoDialog extends StatefulWidget {
  const _IntroVideoDialog();

  @override
  State<_IntroVideoDialog> createState() => _IntroVideoDialogState();
}

class _IntroVideoDialogState extends State<_IntroVideoDialog> {
  late final VideoPlayerController _controller;
  Object? _loadError;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.asset(
      'assets/videos/tutormatch-intro.mp4',
    );
    _initialize();
  }

  Future<void> _initialize() async {
    try {
      await _controller.initialize();
      if (!mounted) return;
      setState(() {});
      await _controller.play();
    } on PlatformException catch (error) {
      debugPrint('Could not load TutorMatch intro video: $error');
      if (mounted) setState(() => _loadError = error);
    } on FlutterError catch (error) {
      debugPrint('Could not load TutorMatch intro asset: $error');
      if (mounted) setState(() => _loadError = error);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final initialized = _controller.value.isInitialized;
    return Dialog(
      backgroundColor: context.appPalette.ink,
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1000),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'TutorMatch A.I. — How It Works',
                      style: TextStyle(
                        color: context.appPalette.cream,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close video',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                    color: context.appPalette.cream,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              AspectRatio(
                aspectRatio: initialized
                    ? _controller.value.aspectRatio
                    : 16 / 9,
                child: _loadError != null
                    ? Center(
                        child: Text(
                          'The intro video could not be loaded.',
                          style: TextStyle(color: context.appPalette.cream),
                        ),
                      )
                    : initialized
                    ? VideoPlayer(_controller)
                    : const Center(
                        child: CircularProgressIndicator(
                          color: AppColors.orange,
                        ),
                      ),
              ),
              if (initialized && _loadError == null) ...[
                VideoProgressIndicator(
                  _controller,
                  allowScrubbing: true,
                  colors: VideoProgressColors(
                    playedColor: AppColors.orange,
                    bufferedColor: context.appPalette.muted,
                    backgroundColor: context.appPalette.creamSoft,
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: IconButton(
                    tooltip: _controller.value.isPlaying ? 'Pause' : 'Play',
                    onPressed: () {
                      setState(() {
                        _controller.value.isPlaying
                            ? _controller.pause()
                            : _controller.play();
                      });
                    },
                    icon: Icon(
                      _controller.value.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                    ),
                    color: context.appPalette.cream,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
