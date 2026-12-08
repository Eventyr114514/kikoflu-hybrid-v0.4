import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kikoeru_flutter/l10n/app_localizations.dart';
import 'package:kikoeru_flutter/src/widgets/pagination_bar.dart';

void main() {
  testWidgets('bottom bar can change items per page', (tester) async {
    int? selected;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          body: PaginationBar(
            currentPage: 1,
            pageSize: 40,
            totalCount: 120,
            hasMore: true,
            isLoading: false,
            onNextPage: () {},
            onPageSizeChanged: (value) => selected = value,
          ),
        ),
      ),
    );

    expect(find.text('40 items per page'), findsOneWidget);

    await tester.tap(find.text('40 items per page'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('60 items per page').last);
    await tester.pumpAndSettle();

    expect(selected, 60);
  });

  testWidgets('items-per-page control remains available on a single page', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          body: PaginationBar(
            currentPage: 1,
            pageSize: 40,
            totalCount: 12,
            hasMore: false,
            isLoading: false,
            onPageSizeChanged: (_) {},
          ),
        ),
      ),
    );

    expect(find.text('40 items per page'), findsOneWidget);
  });
}
