import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:licoup/src/contracts/plugin_page_resource_models.dart';
import 'package:licoup/src/contracts/plugin_window_host_models.dart';
import 'package:licoup/src/frontend/features/plugin_window/ui/plugin_window_view.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';
import 'package:licoup/src/presentation/plugin_window/plugin_window_binding.dart';
import 'package:licoup/src/presentation/plugin_window/plugin_window_intent.dart';
import 'package:licoup/src/projections/plugin_window/plugin_window_presentation_source.dart';

import 'support/plugin_window_fixture.dart';

const _pluginId = 'example.plugin.workflow';

Map<String, dynamic> _samplePageJson({int badgeCount = 2}) => <String, dynamic>{
  'schema': pluginPageResourceSchema,
  'pluginId': _pluginId,
  'generation': 1,
  'title': 'Workflow Coordinator',
  'badgeCount': badgeCount,
  'banner': {
    'tone': 'info',
    'title': 'Standby carrier ready',
    'detail': 'Switch carrier ownership without dropping active steps.',
    'actions': [
      {'id': 'handoff.takeover', 'label': 'Take Over', 'emphasized': true},
    ],
  },
  'sections': [
    {
      'id': 'overview',
      'kind': 'summary',
      'title': 'Overview',
      'items': [
        {'label': 'Status', 'value': 'Connected', 'tone': 'success'},
        {'label': 'Key', 'value': 'ed25519:abcd1234', 'monospace': true},
      ],
    },
    {
      'id': 'queue',
      'kind': 'table',
      'title': 'Queue',
      'columns': [
        {'id': 'name', 'label': 'Task'},
        {'id': 'state', 'label': 'State'},
      ],
      'rows': [
        {
          'id': 'item-1',
          'cells': {'name': 'Verify build', 'state': 'Pending'},
          'badge': 'Ready',
          'badgeTone': 'info',
          'actions': [
            {'id': 'queue.run', 'label': 'Run'},
          ],
        },
      ],
    },
    {
      'id': 'stages',
      'kind': 'progress',
      'title': 'Stages',
      'progress': 0.5,
      'steps': [
        {'id': 's1', 'label': 'Prepare', 'status': 'succeeded'},
        {'id': 's2', 'label': 'Execute', 'status': 'running'},
      ],
    },
    {
      'id': 'prefs',
      'kind': 'settings',
      'title': 'Plugin Settings',
      'submitActionId': 'settings.save',
      'submitLabel': 'Save',
      'fields': [
        {
          'id': 'autoSync',
          'kind': 'boolean',
          'label': 'Auto Sync',
          'value': false,
          'actionId': 'settings.toggle',
        },
        {
          'id': 'mode',
          'kind': 'select',
          'label': 'Mode',
          'value': 'balanced',
          'options': [
            {'value': 'balanced', 'label': 'Balanced'},
            {'value': 'strict', 'label': 'Strict'},
          ],
        },
      ],
    },
  ],
};

void main() {
  group('PluginPageResource validation', () {
    test('parses valid licoup.ui.page-resource.v1 payload', () {
      final page = PluginPageResource.fromJson(_samplePageJson());
      expect(page.pluginId, _pluginId);
      expect(page.generation, 1);
      expect(page.badgeCount, 2);
      expect(page.banner?.title, 'Standby carrier ready');
      expect(page.sections, hasLength(4));
    });

    test('rejects wrong schema and forbidden script/code keys', () {
      expect(
        () => PluginPageResource.fromJson({
          ..._samplePageJson(),
          'schema': 'other.schema.v1',
        }),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            pluginPageInvalidPayload,
          ),
        ),
      );
      expect(
        () => PluginPageResource.fromJson({
          ..._samplePageJson(),
          'banner': {'tone': 'info', 'title': 'Hi', 'script': 'alert(1)'},
        }),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            pluginPageInvalidPayload,
          ),
        ),
      );
    });
  });

  group('PluginDeclarativePageView', () {
    testWidgets('renders sections and dispatches actions & settings toggles', (
      tester,
    ) async {
      final port = FakePluginWindowHostPort();
      final source = PluginWindowPresentationSource(port: port);
      final binding = PluginWindowBinding(
        projection: source,
        intents: source,
        effects: source,
      );
      addTearDown(() async {
        await source.dispose();
        await port.close();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: buildLicoTheme(platformBrightness: Brightness.light),
          home: Scaffold(
            body: PluginWindowView(binding: binding, pluginId: _pluginId),
          ),
        ),
      );

      port.publish([pluginManifest(_pluginId, name: 'Workflow Coordinator')]);
      await tester.pump();
      source.send(const OpenPluginWindow(_pluginId));
      await tester.pump();

      port.sessions[_pluginId]!.emit(
        PluginWindowReady(
          PluginWindowContentView(
            viewType: pluginPageResourceSchema,
            parameters: {'pageJson': jsonEncode(_samplePageJson())},
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const Key('plugin-declarative-page')), findsOneWidget);
      expect(find.text('Workflow Coordinator'), findsOneWidget);
      expect(find.text('Standby carrier ready'), findsOneWidget);
      expect(find.text('ed25519:abcd1234'), findsOneWidget);
      expect(find.text('Verify build'), findsOneWidget);
      expect(find.text('Prepare'), findsOneWidget);

      await tester.tap(
        find.byKey(const Key('plugin-page-action-handoff.takeover')),
      );
      await tester.pump();

      await tester.ensureVisible(
        find.byKey(const Key('plugin-page-action-queue.run-item-1')),
      );
      await tester.tap(
        find.byKey(const Key('plugin-page-action-queue.run-item-1')),
      );
      await tester.pump();

      await tester.ensureVisible(
        find.byKey(const Key('plugin-page-setting-autoSync')),
      );
      await tester.tap(find.byKey(const Key('plugin-page-setting-autoSync')));
      await tester.pump();

      final dispatched = port.sessions[_pluginId]!.dispatchedActions;
      expect(dispatched, hasLength(3));
      expect(dispatched[0].actionId, 'handoff.takeover');
      expect(dispatched[1].actionId, 'queue.run');
      expect(dispatched[1].targetId, 'item-1');
      expect(dispatched[2].actionId, 'settings.toggle');
      expect(dispatched[2].targetId, 'autoSync');
      expect(dispatched[2].values, {'autoSync': true});
    });
  });
}
