import '../api/chat_api_types.dart';

const answerPreparing = '답변을 준비하고 있어요';

/// chatbot-fe의 generationProgressText와 같은 문구와 우선순위를 사용한다.
/// 시간 경과나 서버의 상세 label 대신 실제 SSE 도구 상태로 진행 상황을 표시한다.
String generationProgressText(List<ResearchStep> steps) {
  final runningKinds = {
    for (final step in steps)
      if (step.kind != 'research' && step.status == ResearchStepStatus.running)
        step.kind,
  };
  if (runningKinds.length > 1) return '자료를 살펴보고 있어요';
  if (runningKinds.isNotEmpty) {
    return switch (runningKinds.single) {
      'search_documents' => '문서를 찾고 있어요',
      'search_notices' => '관련 공지를 찾고 있어요',
      'get_notice' => '공지 내용을 확인하고 있어요',
      'search_web' => '웹에서 자료를 찾고 있어요',
      _ => '필요한 정보를 확인하고 있어요',
    };
  }

  for (final step in steps) {
    if (step.kind == 'research') {
      if (step.status == ResearchStepStatus.done) return '답변을 정리하고 있어요';
      break;
    }
  }
  return steps.isNotEmpty ? '조금 더 생각하고 있어요' : answerPreparing;
}
