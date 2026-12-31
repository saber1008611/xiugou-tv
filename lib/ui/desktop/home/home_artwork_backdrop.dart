part of 'netflix_home_view.dart';

/// Lightweight transparent backdrop host.
///
/// The actual pre-baked (`96x96`) poster ambient glow is owned globally by
/// [GlobalAmbientBackdrop] in `DesktopWindowFrame`, so switching pages never
/// flashes white and scrolling does ZERO synchronous rasterization or card
/// traversal on the UI thread.
class _HomeBackdrop extends StatefulWidget {
  const _HomeBackdrop({super.key, required this.home, required this.child});
  final NetflixHomeView home;
  final Widget child;

  @override
  State<_HomeBackdrop> createState() => _HomeBackdropState();
}

class _HomeBackdropState extends State<_HomeBackdrop> {
  _HeroPlateState? hero;

  void schedule() {
    final slide = hero;
    final img = slide?.widget.frame?.image;
    if (img != null) {
      AmbientPosterBackdropController.instance.publishFromImage(
        img,
        identity: slide!.widget.frame,
      );
    }
  }

  bool _scroll(ScrollNotification event) =>
      widget.home.onScrollNotification?.call(event) ?? false;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.transparent,
    child: NotificationListener<ScrollNotification>(
      onNotification: _scroll,
      child: widget.child,
    ),
  );
}

/// Zero-overhead passthrough kept so existing call sites stay clean without
/// attaching per-card FocusNodes or RenderProxyBox probes during scroll.
class _PosterAnchor extends StatelessWidget {
  const _PosterAnchor({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}
