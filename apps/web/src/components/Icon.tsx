// SPDX-License-Identifier: GPL-2.0-or-later
// The semantic icon names of design/icons.json, drawn with Lucide (ISC) at the token size and stroke.
import {
  Activity, Bell, Bookmark, BookmarkCheck, CheckCheck, ChevronRight, CircleCheck, CircleX, CloudOff, DatabaseZap, Download,
  ExternalLink, Eye, EyeOff, FilePen, FolderTree, Globe, History, House, ImagePlus, Info, Languages, LayoutDashboard, Lock,
  LogIn, LogOut, MapPin, Plus, Search, Send, Settings, Share2, SquarePen, Trash2, TriangleAlert, Users, X, ArrowLeft, Sun, Moon, Monitor,
  type LucideIcon,
} from 'lucide-react';

export const ICONS = {
  home: House,
  browse: FolderTree,
  search: Search,
  saved: Bookmark,
  edit: SquarePen,
  drafts: FilePen,
  create: Plus,
  media: ImagePlus,
  location: MapPin,
  translate: Languages,
  versions: History,
  dashboard: LayoutDashboard,
  approvals: CheckCheck,
  notifications: Bell,
  users: Users,
  cache: DatabaseZap,
  system: Activity,
  settings: Settings,
  share: Share2,
  bookmark: Bookmark,
  bookmarked: BookmarkCheck,
  offline: CloudOff,
  download: Download,
  publish: Send,
  discard: Trash2,
  preview: Eye,
  hide: EyeOff,
  lock: Lock,
  warning: TriangleAlert,
  error: CircleX,
  success: CircleCheck,
  info: Info,
  site: Globe,
  signin: LogIn,
  signout: LogOut,
  openExternal: ExternalLink,
  chevron: ChevronRight,
  // not in design/icons.json yet (proposed there): close, back and the appearance choices
  close: X,
  back: ArrowLeft,
  light: Sun,
  dark: Moon,
  auto: Monitor,
} satisfies Record<string, LucideIcon>;

export type IconName = keyof typeof ICONS;

interface IconProps {
  name: IconName;
  /** an accessible name; without one the icon is decorative and hidden from assistive technology */
  label?: string;
  size?: number;
  className?: string;
}

export function Icon({ name, label, size = 24, className }: IconProps) {
  const Glyph = ICONS[name];
  return (
    <Glyph
      size={size}
      strokeWidth={1.75}
      absoluteStrokeWidth={false}
      className={className ? `icon ${className}` : 'icon'}
      aria-hidden={label ? undefined : true}
      aria-label={label}
      role={label ? 'img' : undefined}
      focusable="false"
    />
  );
}
