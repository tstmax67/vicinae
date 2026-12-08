#pragma once
#include <cstdint>

enum class Keybind : uint8_t {
  ToggleActionPanel = 0,
  OpenSearchAccessorySelector,
  OpenSettings,

  // list navigation keybinds
  ListHalfPageUp,
  ListHalfPageDown,
  ListPageUp,
  ListPageDown,

  // common action keybinds
  OpenAction,
  CopyAction,
  CopyNameAction,
  CopyPathAction,
  SaveAction,
  DuplicateAction,
  PasteAction,
  NewAction,
  PinAction,
  RemoveAction,
  DangerousRemoveAction,
  RunAsAdministrator,
  EditAction,
  EditSecondaryAction,
  MoveUpAction,
  MoveDownAction,
  RefreshAction,

  KeybindEnd,
};
