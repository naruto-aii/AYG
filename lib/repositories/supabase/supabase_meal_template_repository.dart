import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/meal_template.dart';
import '../../utils/record_timestamp.dart';
import '../postgrest_pages.dart';
import 'food_master_row_mapper.dart';
import 'supabase_error_mapper.dart';
import 'utc_timestamp_upsert.dart';

class SupabaseMealTemplateRepository {
  SupabaseMealTemplateRepository({SupabaseClient? client})
    : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  Future<List<MealTemplate>> pullAllOwn(String userId) async {
    try {
      final rows = await fetchAllUserRows(
        _client,
        table: 'meal_templates',
        userId: userId,
        orderBy: const ['updated_at', 'template_id'],
      );
      return rows.map(FoodMasterRowMapper.mealTemplateFromRow).toList();
    } catch (error) {
      throw SupabaseErrorMapper.map(error, context: 'meal_templates pull');
    }
  }

  Future<List<MealTemplateItem>> pullItems({
    required String userId,
    required String templateId,
  }) async {
    try {
      final rows = await _client
          .from('meal_template_items')
          .select()
          .eq('user_id', userId)
          .eq('template_id', templateId)
          .order('sort_order');
      return rows.map(FoodMasterRowMapper.mealTemplateItemFromRow).toList();
    } catch (error) {
      throw SupabaseErrorMapper.map(error, context: 'meal_template_items pull');
    }
  }

  Future<Map<String, List<MealTemplateItem>>> pullAllItems(
    String userId,
  ) async {
    try {
      final rows = await fetchAllUserRows(
        _client,
        table: 'meal_template_items',
        userId: userId,
        orderBy: const ['template_id', 'sort_order', 'item_id'],
      );
      final grouped = <String, List<MealTemplateItem>>{};
      for (final row in rows) {
        final item = FoodMasterRowMapper.mealTemplateItemFromRow(row);
        final templateId = row['template_id'] as String;
        grouped.putIfAbsent(templateId, () => []).add(item);
      }
      return grouped;
    } catch (error) {
      throw SupabaseErrorMapper.map(
        error,
        context: 'meal_template_items pull all',
      );
    }
  }

  Future<void> pushTemplateWithItems({
    required String userId,
    required MealTemplate template,
    required List<MealTemplateItem> items,
  }) async {
    try {
      final templateRow = FoodMasterRowMapper.mealTemplateToRow(
        template,
        userId: userId,
      );
      await upsertWithTimestampFlagFallback(
        sendUtc: () => _client
            .from('meal_templates')
            .upsert(templateRow, onConflict: 'user_id,template_id'),
        sendLegacy: () => _client
            .from('meal_templates')
            .upsert(
              withoutUtcTimestampFlag(
                templateRow,
                timestampKeys: const [
                  'last_validated_at',
                  'last_used_at',
                  'updated_at',
                  'deleted_at',
                ],
              ),
              onConflict: 'user_id,template_id',
            ),
      );

      if (items.isEmpty) {
        await _client
            .from('meal_template_items')
            .delete()
            .eq('user_id', userId)
            .eq('template_id', template.templateId);
        return;
      }

      final itemRows = [
        for (final item in items)
          FoodMasterRowMapper.mealTemplateItemToRow(
            item,
            userId: userId,
            templateId: template.templateId,
          ),
      ];
      await upsertWithTimestampFlagFallback(
        sendUtc: () => _client
            .from('meal_template_items')
            .upsert(itemRows, onConflict: 'user_id,item_id'),
        sendLegacy: () => _client
            .from('meal_template_items')
            .upsert(
              legacyTimestampRows(
                itemRows,
                timestampKeys: const ['snapshot_saved_at'],
              ),
              onConflict: 'user_id,item_id',
            ),
      );

      final keepIds = items.map((item) => item.itemId).toSet();
      final existingRows = await _client
          .from('meal_template_items')
          .select('item_id')
          .eq('user_id', userId)
          .eq('template_id', template.templateId);
      for (final row in existingRows) {
        final itemId = row['item_id'] as String;
        if (!keepIds.contains(itemId)) {
          await _client
              .from('meal_template_items')
              .delete()
              .eq('user_id', userId)
              .eq('item_id', itemId);
        }
      }
    } catch (error) {
      throw SupabaseErrorMapper.map(
        error,
        context: 'meal_templates push with items',
      );
    }
  }

  Future<void> pushAllOwn({
    required String userId,
    required List<MealTemplate> templates,
    required Map<String, List<MealTemplateItem>> itemsByTemplateId,
  }) async {
    for (final template in templates) {
      await pushTemplateWithItems(
        userId: userId,
        template: template,
        items: itemsByTemplateId[template.templateId] ?? const [],
      );
    }
  }
}
