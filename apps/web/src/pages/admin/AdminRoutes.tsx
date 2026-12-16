// SPDX-License-Identifier: GPL-2.0-or-later
import { Route, Routes } from 'react-router';
import { NotFound } from '../NotFound';
import { Approvals } from './Approvals';
import { Cache } from './Cache';
import { Dashboard } from './Dashboard';
import { Notifications } from './Notifications';
import { System } from './System';
import { Users } from './Users';

export default function AdminRoutes() {
  return (
    <Routes>
      <Route index element={<Dashboard />} />
      <Route path="approvals" element={<Approvals />} />
      <Route path="notifications" element={<Notifications />} />
      <Route path="users" element={<Users />} />
      <Route path="cache" element={<Cache />} />
      <Route path="system" element={<System />} />
      <Route path="*" element={<NotFound />} />
    </Routes>
  );
}
