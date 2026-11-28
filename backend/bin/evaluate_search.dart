import 'dart:convert';
import 'dart:io';

import '../lib/search/search_evaluation.dart';

Future<void> main() async {
  final reference =
      Directory.current.parent.path +
      '${Platform.pathSeparator}reference'
          '${Platform.pathSeparator}TutorMatch_Referrence-master'
          '${Platform.pathSeparator}mock'
          '${Platform.pathSeparator}';
  final seed =
      jsonDecode(await File('${reference}seed.json').readAsString())
          as Map<String, Object?>;
  final labels =
      jsonDecode(
            await File('${reference}evaluation_labels.json').readAsString(),
          )
          as Map<String, Object?>;
  final metrics = SearchEvaluation.run(seed: seed, labels: labels);
  stdout.writeln('TutorMatch search relevance evaluation');
  stdout.writeln('Queries: ${(labels['queries']! as List).length}');
  for (final entry in metrics.entries) {
    final values = entry.value;
    stdout.writeln(
      '${entry.key}: P@1=${values['p@1']}, '
      'P@3=${values['p@3']}, P@5=${values['p@5']}, MRR=${values['mrr']}',
    );
  }
}
