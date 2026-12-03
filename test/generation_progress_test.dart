import 'package:flutter_test/flutter_test.dart';
import 'package:gist_chatbot_flutter/src/api/chat_api_types.dart';
import 'package:gist_chatbot_flutter/src/state/generation_progress.dart';

ResearchStep step(String kind, ResearchStepStatus status) => ResearchStep(
  id: kind,
  kind: kind,
  status: status,
  label: '신청 기간과 절차를 자세히 찾아보고 있어요',
  thought: '상세 설명은 단계 목록에만 표시해요',
);

void main() {
  test('tool headers match the web without exposing detailed labels', () {
    const labels = {
      'search_documents': '문서를 찾고 있어요',
      'search_notices': '관련 공지를 찾고 있어요',
      'get_notice': '공지 내용을 확인하고 있어요',
      'search_web': '웹에서 자료를 찾고 있어요',
      'future_tool': '필요한 정보를 확인하고 있어요',
    };
    for (final entry in labels.entries) {
      final tool = step(entry.key, ResearchStepStatus.running);
      expect(generationProgressText([tool]), entry.value);
      expect(tool.label, '신청 기간과 절차를 자세히 찾아보고 있어요');
      expect(tool.thought, '상세 설명은 단계 목록에만 표시해요');
    }
  });

  test(
    'active tools take priority over aggregate completion and event order',
    () {
      final docs = step('search_documents', ResearchStepStatus.running);
      final notice = step('get_notice', ResearchStepStatus.running);
      final done = step('research', ResearchStepStatus.done);
      expect(generationProgressText([docs, notice, done]), '자료를 살펴보고 있어요');
      expect(generationProgressText([done, notice, docs]), '자료를 살펴보고 있어요');
      expect(generationProgressText([docs, docs, done]), '문서를 찾고 있어요');
      expect(
        generationProgressText([
          docs,
          step('get_notice', ResearchStepStatus.done),
          done,
        ]),
        '문서를 찾고 있어요',
      );
    },
  );

  test('preparation, thinking and writing reflect actual step completion', () {
    expect(generationProgressText([]), '답변을 준비하고 있어요');
    expect(
      generationProgressText([step('research', ResearchStepStatus.running)]),
      '조금 더 생각하고 있어요',
    );
    for (final status in [
      ResearchStepStatus.done,
      ResearchStepStatus.failed,
      ResearchStepStatus.stopped,
    ]) {
      expect(
        generationProgressText([step('get_notice', status)]),
        '조금 더 생각하고 있어요',
      );
    }
    expect(
      generationProgressText([step('research', ResearchStepStatus.failed)]),
      '조금 더 생각하고 있어요',
    );
    expect(
      generationProgressText([
        step('research', ResearchStepStatus.done),
        step('search_documents', ResearchStepStatus.done),
      ]),
      '답변을 정리하고 있어요',
    );
  });
}
