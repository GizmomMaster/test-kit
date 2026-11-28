---
type: entity
title: LightBPM — BPMN-диаграммы
description: Детализация Abdt.LightBpm — поддерживаемые элементы BPMN (serviceTask, receiveTask, gateway, subProcess, callActivity, boundary events) и XML-примеры.
tags: [abdt, lightbpm, bpmn, camunda-modeler, xml, boundary-events]
updated: 2026-11-04
sources:
  - https://kb.akbars.ru/x/qCMpG (Confluence, "Abdt.LightBpm Development Guide", pageId=405349288)
  - https://gitlab.akbars.tech/livebpm/abdt.lightbpm (GitLab, branch=dev)
---

# LightBPM — BPMN-диаграммы

> Детализация [[entities/abdt-lightbpm]]: поддерживаемые элементы BPMN и XML-примеры.
> Хендлеры — [[entities/abdt-lightbpm-handlers]]; запуск и управление процессами —
> [[entities/abdt-lightbpm-management]].

## Создание схемы

Создайте файл BPMN-схемы (v7.x) с помощью Camunda Modeler и разместите в папке `resources/bpmn/` хостовой сборки. Для валидации файл должен быть добавлен как `AdditionalFiles`.

### Поддерживаемые элементы

| Элемент | Описание |
|---------|----------|
| `startEvent` | Стартовое событие (только без начального сообщения/таймера) |
| `endEvent` | Завершающее событие (пустое или с escalation) |
| `serviceTask` | Внешняя задача (`camunda:type="external"`, `camunda:topic`) |
| `receiveTask` | Ожидание сообщения (должен иметь `messageRef`) |
| `exclusiveGateway` | Исключающий gateway (XOR) |
| `parallelGateway` | Параллельный gateway (AND) |
| `inclusiveGateway` | Включающий gateway (OR) |
| `subProcess` | Подпроцесс (collapsed/uncollapsed) |
| `callActivity` | Вызов другого процесса (`calledElement`) |
| `timerEventDefinition` | Таймер (на границе или внутри catchEvent) |
| `errorEventDefinition` | Ошибка (на границе) |
| `escalationEventDefinition` | Эскалация (на границе) |
| `messageEventDefinition` | Сообщение |

### Примеры BPMN-элементов (XML)

**Service Task:**
```xml
<bpmn:serviceTask id="Task1" name="My Task" camunda:type="external" camunda:topic="MyTask">
  <bpmn:incoming>Flow_1</bpmn:incoming>
  <bpmn:outgoing>Flow_2</bpmn:outgoing>
</bpmn:serviceTask>
```

> Требования: `camunda:type="external"` — обязательный атрибут; `camunda:topic` — имя handler-а.

**Receive Task:**
```xml
<bpmn:receiveTask id="WaitForApproval" name="Wait for Approval" messageRef="ApprovalMessage">
  <bpmn:incoming>Flow_1</bpmn:incoming>
  <bpmn:outgoing>Flow_2</bpmn:outgoing>
</bpmn:receiveTask>
<bpmn:message id="ApprovalMessage" name="ApprovalMessage" />
```

**Exclusive Gateway (XOR):**
```xml
<bpmn:exclusiveGateway id="Gateway_1" name="Check Amount" default="Flow_high">
  <bpmn:incoming>Flow_1</bpmn:incoming>
  <bpmn:outgoing>Flow_high</bpmn:outgoing>
  <bpmn:outgoing>Flow_low</bpmn:outgoing>
</bpmn:exclusiveGateway>
<bpmn:sequenceFlow id="Flow_high" name=">= 1000" sourceRef="Gateway_1" targetRef="Task_high">
  <bpmn:conditionExpression xsi:type="bpmn:tFormalExpression">${Amount >= 1000}</bpmn:conditionExpression>
</bpmn:sequenceFlow>
<bpmn:sequenceFlow id="Flow_low" name="< 1000" sourceRef="Gateway_1" targetRef="Task_low" />
```

**Parallel Gateway (AND):**
```xml
<bpmn:parallelGateway id="Fork" />
<bpmn:parallelGateway id="Join" />
```

**Sub Process:**
```xml
<bpmn:subProcess id="SubProcess_1" name="Sub Process">
  <bpmn:startEvent id="SubStart" />
  <bpmn:endEvent id="SubEnd" />
</bpmn:subProcess>
```

**Call Activity:**
```xml
<bpmn:callActivity id="CallProcess" name="Call Process" calledElement="AnotherProcess">
  <bpmn:incoming>Flow_1</bpmn:incoming>
  <bpmn:outgoing>Flow_2</bpmn:outgoing>
</bpmn:callActivity>
```

**Timer Boundary Event:**
```xml
<bpmn:serviceTask id="Task1" name="Task 1" camunda:type="external" camunda:topic="Task1" />
<bpmn:boundaryEvent id="TimerBoundary" attachedToRef="Task1">
  <bpmn:timerEventDefinition>
    <bpmn:timeDuration xsi:type="bpmn:tFormalExpression">PT10S</bpmn:timeDuration>
  </bpmn:timerEventDefinition>
</bpmn:boundaryEvent>
<bpmn:serviceTask id="TimeoutTask" name="Timeout" camunda:type="external" camunda:topic="Timeout" />
<bpmn:sequenceFlow id="Flow_timeout" sourceRef="TimerBoundary" targetRef="TimeoutTask" />
```

**Error Boundary Event:**
```xml
<bpmn:boundaryEvent id="ErrorBoundary" attachedToRef="Task1">
  <bpmn:errorEventDefinition errorRef="MyError" />
</bpmn:boundaryEvent>
<bpmn:endEvent id="ErrorEnd">
  <bpmn:incoming>Flow_error</bpmn:incoming>
</bpmn:endEvent>
<bpmn:sequenceFlow id="Flow_error" sourceRef="ErrorBoundary" targetRef="ErrorEnd" />
<bpmn:error id="MyError" name="MyError" />
```

**Escalation Boundary Event:**
```xml
<bpmn:subProcess id="SubProcess_1" name="Sub Process"><!-- ... --></bpmn:subProcess>
<bpmn:boundaryEvent id="EscalationBoundary" attachedToRef="SubProcess_1">
  <bpmn:escalationEventDefinition escalationRef="MyEscalation" />
</bpmn:boundaryEvent>
<bpmn:serviceTask id="EscalationTask" name="Escalation" camunda:type="external" camunda:topic="Escalation" />
<bpmn:sequenceFlow id="Flow_escalation" sourceRef="EscalationBoundary" targetRef="EscalationTask" />
<bpmn:escalation id="MyEscalation" name="MyEscalation" escalationCode="30" />
```

## Связанные страницы

- [[entities/abdt-lightbpm]] — обзор, конфигурация, сравнение с LiveBPM
- [[entities/abdt-lightbpm-handlers]] — реализация handler-ов для serviceTask
- [[entities/abdt-lightbpm-management]] — запуск процесса, сообщения, Management API
