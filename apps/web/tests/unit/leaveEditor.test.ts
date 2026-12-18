import { leaveEditor } from '../../src/editor/leave';

describe('leaving the editor after a discard', () => {
  it('goes back when the editor was opened from a page of the app', () => {
    const navigate = vi.fn();
    leaveEditor(navigate, { idx: 3 });
    expect(navigate).toHaveBeenCalledWith(-1);
  });
  it('goes to My drafts when the editor was the first page of the tab', () => {
    const navigate = vi.fn();
    leaveEditor(navigate, { idx: 0 });
    expect(navigate).toHaveBeenCalledWith('/edit/drafts', { replace: true });
    leaveEditor(navigate, null);
    expect(navigate).toHaveBeenLastCalledWith('/edit/drafts', { replace: true });
  });
});
