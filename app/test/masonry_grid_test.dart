import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/ui/masonry_grid.dart';

void main() {
  test('masonry packs tiles into the shortest column without gaps', () {
    const aspects = [1.0, 0.5, 2.0, 1.0, 0.5, 2.0, 1.0];
    final layout = OrbitMasonryLayout.compute(
      itemCount: aspects.length,
      columns: 3,
      width: 300,
      spacing: 2,
      aspectRatioAt: (i) => aspects[i],
    );

    expect(layout.cells, hasLength(aspects.length));
    const columnWidth = (300 - 2 * 2) / 3;
    final byColumn = <int, List<OrbitMasonryCell>>{};
    for (final cell in layout.cells) {
      final column =
          ((cell.crossAxisOffset + 0.001) / (columnWidth + 2)).floor();
      byColumn.putIfAbsent(column, () => []).add(cell);
      expect(cell.width, closeTo(columnWidth, 0.001));
      expect(cell.height, closeTo(columnWidth / aspects[cell.index], 0.001));
    }
    for (final column in byColumn.values) {
      column.sort((a, b) => a.scrollOffset.compareTo(b.scrollOffset));
      expect(column.first.scrollOffset, 0);
      for (var i = 1; i < column.length; i++) {
        expect(
          column[i].scrollOffset,
          closeTo(column[i - 1].bottom + 2, 0.001),
        );
      }
    }
    expect(layout.extent, greaterThan(0));
    expect(
      layout.cells.map((cell) => cell.index).toSet(),
      {0, 1, 2, 3, 4, 5, 6},
    );
  });

  test('masonry clamps aspect ratios and keeps an empty layout safe', () {
    final layout = OrbitMasonryLayout.compute(
      itemCount: 2,
      columns: 2,
      width: 200,
      spacing: 2,
      aspectRatioAt: (i) => i == 0 ? 10.0 : 0.01,
    );
    expect(layout.cells[0].height, closeTo(layout.cells[0].width / 2.0, 0.001));
    expect(layout.cells[1].height, closeTo(layout.cells[1].width / 0.5, 0.001));

    final empty = OrbitMasonryLayout.compute(
      itemCount: 0,
      columns: 3,
      width: 300,
      spacing: 2,
      aspectRatioAt: (_) => 1,
    );
    expect(empty.cells, isEmpty);
    expect(empty.extent, 0);
  });
}
