// SPDX-License-Identifier: GPL-2.0-or-later
import { Route, Routes } from 'react-router';
import { NotFound } from '../NotFound';
import { Create } from './Create';
import { Drafts } from './Drafts';
import { Edit } from './Edit';
import { Media } from './Media';
import { ObjectTools } from './ObjectTools';

export default function EditorRoutes() {
  return (
    <Routes>
      <Route path="drafts" element={<Drafts />} />
      <Route path="new" element={<NewOrCreate />} />
      <Route path="media" element={<Media />} />
      <Route path=":contentId/locations" element={<ObjectTools tab="locations" />} />
      <Route path=":contentId/translations" element={<ObjectTools tab="translations" />} />
      <Route path=":contentId/versions" element={<ObjectTools tab="versions" />} />
      <Route path=":contentId/:version" element={<Edit />} />
      <Route path="*" element={<NotFound />} />
    </Routes>
  );
}

/** /edit/new without a class is E2 (pick parent and class); with parent and class it is E3 on a new draft. */
function NewOrCreate() {
  const params = new URLSearchParams(window.location.search);
  return params.get('class') && params.get('parent') ? <Edit /> : <Create />;
}
