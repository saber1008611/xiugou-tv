part of 'vod_detail_dialog.dart';

class _DetailSectionHeading extends StatelessWidget {
  const _DetailSectionHeading({required this.title, this.caption});

  final String title;
  final String? caption;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 32),
      child: Row(
        spacing: 12,
        children: [
          Flexible(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: TextStyle(
                  fontSize: context.isGlass
                      ? MediaQuery.sizeOf(context).width <= 720
                            ? 20
                            : MediaQuery.sizeOf(context).width <= 979
                            ? 22
                            : MediaQuery.sizeOf(context).width < 1600
                            ? 26
                            : 30
                      : AppType.h2,
                  height: 1.35,
                  fontWeight: FontWeight.w600,
                  color: context.palette.t1,
                ),
              ),
            ),
          ),
          if (caption case final text?)
            Flexible(
              flex: 5,
              child: Text(
                text,
                style: TextStyle(
                  fontSize: AppType.caption,
                  height: 1.5,
                  color: context.palette.t3,
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
