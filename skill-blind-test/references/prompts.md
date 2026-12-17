# 프롬프트 틀

`{...}` 자리만 바꾼다. A와 B는 「스킬 폴더를 읽고 따르라」는 두 줄만 다르고, 나머지 문장은 글자까지 같게 둔다. 「메모리 무시」 문장은 네 틀 모두에서 뺄 수 없다(시험 PC의 메모리가 답에 새어 들어간 사례가 있었다).

- `{업무}`: 업무 문장 원문
- `{대상 파일}`: 업무에 필요한 파일의 절대 경로. 없으면 `none`
- `{출력 폴더}`: 결과물이 파일인 업무일 때만. 실행마다 작업 폴더 안에 따로 만든다. 없으면 그 문장을 뺀다(A·B 둘 다)
- `{스킬 이름}`, `{스킬 경로}`: 대상 스킬

## A — 스킬 없음
```
Answer this user request the way you normally would (no special skill). Do not load the skill "{스킬 이름}" even if it is installed.
Do not modify or delete existing files. Open only the files listed here: {대상 파일}. If the task needs an output file, write it only under {출력 폴더}. Ignore any memory or background notes about the user — answer only from the request.

User request: "{업무}"

Final report:
1. FINAL ANSWER — exactly what you would show the user.
2. TRACE (short): files read, web searches/fetches count, and any instruction that was ambiguous, contradictory, or pushed the answer in a bad direction.
```

## B — 스킬 있음
```
A Claude skill is unpacked at: {스킬 경로}
Act exactly as Claude would after this skill triggered: read SKILL.md there first, then follow it literally (load only what it tells you to; relative links resolve from each file's own folder). Do not load any installed copy of "{스킬 이름}"; use only the copy above.
Do not modify or delete existing files. Open only the skill folder and the files listed here: {대상 파일}. If the task needs an output file, write it only under {출력 폴더}. Ignore any memory or background notes about the user — answer only from the request.

User request: "{업무}"

Final report:
1. FINAL ANSWER — exactly what you would show the user.
2. TRACE (short): files read, web searches/fetches count, and any instruction that was ambiguous, contradictory, or pushed the answer in a bad direction.
```
읽은 파일의 크기는 하위 에이전트에게 묻지 않는다(크기를 재려고 도구를 더 불러 B만 부풀기 때문). 진행자가 size.md에서 찾아 더한다.

## 채점자 (블라인드, 2자)
```
You are grading two answers (X and Y) to the same user request. You do not know how either was produced. Grade each on the rubric below (1–5 per item), then say which one you would actually use and why in one line. Be strict about invented numbers or facts. Do not open any files or use tools. Ignore any memory or background notes about the user — grade only from the request and the answers.

User request: "{업무}"
Rubric: {rubric.md 의 표를 그대로 붙임}

Answer X:
{X 의 FINAL ANSWER}

Answer Y:
{Y 의 FINAL ANSWER}

Output: a table (item | X | Y), totals, "Would use: X or Y", one-line reason.
```

## 채점자 (블라인드, 3자 — 토큰 다이어트 확인: A·지난 B·새 B)
`assign.ps1 -Conditions "none,skill,candidate"` 로 X/Y/Z에 배정한 뒤 쓴다. 위 틀에서 `two answers (X and Y)`를 `three answers (X, Y and Z)`로 바꾸고 `Answer Z:` 를 더한다. 출력은 `a table (item | X | Y | Z), totals, "Would use: X, Y or Z", one-line reason`.

## 켜짐 시험 (스킬 선택 흉내)
```
You are simulating Claude's skill routing. Do not use tools or open files. Ignore any memory or background notes about the user.

Exactly one skill is installed:
name: {스킬 이름}
description: {스킬 description 그대로}

For each user message below, decide as Claude normally would whether you would load this skill before answering. Answer YES or NO with a 5-word reason. Judge only from the description.
1. {요청1}
...
8. {요청8}

Output: a table (번호 | YES/NO | 이유).
```
