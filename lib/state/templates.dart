import '../editor/block.dart';
import '../editor/rich_text.dart';
import '../models/models.dart';

Block _callout(String emoji, String text, {int color = 3}) =>
    Block(type: BlockType.callout, emoji: emoji, colorIndex: color, text: RichContent.plain(text));

Block _table(List<List<String>> rows) => Block(type: BlockType.table, rows: rows);

/// The template gallery's built-in templates. Ids are stable so they can be referenced.
final List<NoteTemplate> builtInTemplates = [
  NoteTemplate(
    id: 'journal',
    name: 'Daily Journal',
    emoji: '☀️',
    category: 'Personal',
    description: 'Gratitude, focus and reflection for the day',
    title: 'Journal · {{date}}',
    builtIn: true,
    blocks: [
      Block(type: BlockType.date),
      ...parseMarkdown('# Grateful for\n- \n- \n- \n\n# Today\'s focus\n[ ] \n\n# Reflections\n'),
      _callout('🌙', 'One thing I learned today:', color: 6),
    ],
  ),
  NoteTemplate(
    id: 'meeting',
    name: 'Meeting Notes',
    emoji: '🗓️',
    category: 'Work',
    description: 'Attendees, agenda, notes and action items',
    title: 'Meeting · {{date}}',
    builtIn: true,
    blocks: [
      Block(type: BlockType.date, includeTime: true),
      ...parseMarkdown('## Attendees\n- \n\n## Agenda\n1. \n\n## Notes\n\n\n## Decisions\n- \n\n## Action items\n[ ] '),
    ],
  ),
  NoteTemplate(
    id: 'project',
    name: 'Project Planner',
    emoji: '🎯',
    category: 'Work',
    description: 'Goals, scope, milestones and risks',
    title: 'Project plan',
    builtIn: true,
    premium: true,
    blocks: [
      _callout('🎯', 'One sentence: what does success look like?', color: 4),
      ...parseMarkdown('## Goals\n- \n\n## Scope\n- In: \n- Out: \n\n## Milestones'),
      _table([
        ['Milestone', 'Owner', 'Due', 'Status'],
        ['', '', '', ''],
        ['', '', '', ''],
      ]),
      ...parseMarkdown('## Risks\n- \n\n## Next steps\n[ ] '),
    ],
  ),
  NoteTemplate(
    id: 'weekly',
    name: 'Weekly Planner',
    emoji: '📅',
    category: 'Personal',
    description: 'Priorities and a day-by-day plan for the week',
    title: 'Week of {{date}}',
    builtIn: true,
    premium: true,
    blocks: [
      ...parseMarkdown('## Top 3 priorities\n1. \n2. \n3. '),
      for (final day in ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Weekend']) ...[
        Block.text(BlockType.toggle, day),
        Block.text(BlockType.todo)..indent = 1,
      ],
      ...parseMarkdown('## Notes for next week\n- '),
    ],
  ),
  NoteTemplate(
    id: 'shopping',
    name: 'Shopping List',
    emoji: '🛒',
    category: 'Personal',
    description: 'A checklist grouped by aisle',
    title: 'Shopping list',
    builtIn: true,
    blocks: parseMarkdown('### Produce\n[ ] \n### Dairy\n[ ] \n### Pantry\n[ ] \n### Household\n[ ] '),
  ),
  NoteTemplate(
    id: 'reading',
    name: 'Reading List',
    emoji: '📚',
    category: 'Learning',
    description: 'Books to read, in progress and finished',
    title: 'Reading list',
    builtIn: true,
    blocks: [
      _table([
        ['Title', 'Author', 'Status', 'Rating'],
        ['', '', 'To read', ''],
        ['', '', '', ''],
      ]),
      ...parseMarkdown('## Currently reading\n- \n\n## Favourite quotes\n> '),
    ],
  ),
  NoteTemplate(
    id: 'study',
    name: 'Study Notes',
    emoji: '🎓',
    category: 'Learning',
    description: 'Cornell-style notes with questions and summary',
    title: 'Study notes',
    builtIn: true,
    premium: true,
    blocks: [
      ...parseMarkdown('## Topic\n\n\n## Key questions\n- \n\n## Notes\n- '),
      Block.text(BlockType.toggle, 'Definitions'),
      Block.text(BlockType.bulleted)..indent = 1,
      ...parseMarkdown('## Summary\n'),
      _callout('🧠', 'Review again in 2 days.', color: 5),
    ],
  ),
  NoteTemplate(
    id: 'travel',
    name: 'Travel Planner',
    emoji: '✈️',
    category: 'Personal',
    description: 'Itinerary, bookings and packing list',
    title: 'Trip to ',
    builtIn: true,
    premium: true,
    blocks: [
      ...parseMarkdown('## Dates & bookings'),
      _table([
        ['Item', 'Details', 'Confirmation'],
        ['Flight', '', ''],
        ['Stay', '', ''],
      ]),
      ...parseMarkdown('## Itinerary'),
      for (final d in ['Day 1', 'Day 2', 'Day 3']) ...[
        Block.text(BlockType.toggle, d),
        Block.text(BlockType.bulleted)..indent = 1,
      ],
      ...parseMarkdown('## Packing list\n[ ] Passport\n[ ] Chargers\n[ ] '),
    ],
  ),
  NoteTemplate(
    id: 'habits',
    name: 'Habit Tracker',
    emoji: '🔁',
    category: 'Personal',
    description: 'Track daily habits across the week',
    title: 'Habits · week of {{date}}',
    builtIn: true,
    premium: true,
    blocks: [
      _callout('💪', 'Mark each day with ✓ when you complete the habit.', color: 4),
      _table([
        ['Habit', 'M', 'T', 'W', 'T', 'F', 'S', 'S'],
        ['Exercise', '', '', '', '', '', '', ''],
        ['Read', '', '', '', '', '', '', ''],
        ['Meditate', '', '', '', '', '', '', ''],
      ]),
      ...parseMarkdown('## Reflection\n'),
    ],
  ),
  NoteTemplate(
    id: 'idea',
    name: 'Idea Capture',
    emoji: '💡',
    category: 'Creative',
    description: 'Problem, idea, why it matters and next steps',
    title: 'Idea: ',
    builtIn: true,
    blocks: [
      ...parseMarkdown(
        '## The problem\n\n\n## The idea\n\n\n## Why it matters\n- \n\n## Open questions\n- \n\n## Next step\n[ ] ',
      ),
    ],
  ),
];
