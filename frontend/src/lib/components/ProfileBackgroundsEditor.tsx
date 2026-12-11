import { useBackgroundPicker, type BackgroundKind } from "#lib/profile-backgrounds";
import ProfileBackgroundPicker from "./ProfileBackgroundPicker";

function Picker({ kind }: { kind: BackgroundKind }) {
  const picker = useBackgroundPicker(kind);
  return (
    <ProfileBackgroundPicker kind={kind} state={picker.state}
      onChoose={(file) => void picker.choose(file)} onSave={(point, strokes) => void picker.save(point, strokes)}
      onReposition={() => void picker.reposition()} onRemove={() => void picker.remove()} onCancel={picker.reset} />
  );
}

/** Edit profile and the signup step (accounts): the private and the public background. */
export default function ProfileBackgroundsEditor() {
  return (
    <div className="profile-backgrounds-editor stack" data-component="ProfileBackgroundsEditor">
      <Picker kind="private" />
      <Picker kind="public" />
    </div>
  );
}
