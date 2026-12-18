import '../models/models.dart';

const builtInTemplates = <NoteTemplate>[
  NoteTemplate(
    id: 'meeting',
    name: 'Meeting notes',
    emoji: '🗓️',
    description: 'Agenda, notes and action items',
    body: '# Attendees\n- \n\n# Agenda\n- \n\n# Notes\n\n\n# Action items\n[ ] ',
  ),
  NoteTemplate(
    id: 'journal',
    name: 'Daily journal',
    emoji: '☀️',
    description: 'Reflect on your day',
    body: '# Grateful for\n- \n\n# Today\'s focus\n- \n\n# Reflections\n',
  ),
  NoteTemplate(
    id: 'project',
    name: 'Project brief',
    emoji: '🎯',
    description: 'Goals, scope and milestones',
    body: '# Overview\n\n\n# Goals\n- \n\n# Scope\n- \n\n# Milestones\n[ ] \n',
  ),
  NoteTemplate(
    id: 'weekly',
    name: 'Weekly review',
    emoji: '🔁',
    description: 'Wins, lessons and next week',
    body: '# Wins\n- \n\n# Lessons\n- \n\n# Next week\n[ ] \n',
  ),
  NoteTemplate(
    id: 'reading',
    name: 'Reading notes',
    emoji: '📖',
    description: 'Highlights and takeaways',
    body: '# Source\n\n\n# Key ideas\n- \n\n# Quotes\n- \n\n# Takeaways\n- \n',
  ),
];
