import { useBackgroundPicker, type BackgroundKind } from "#lib/profile-backgrounds";
import ProfileBackgroundPicker from "./ProfileBackgroundPicker";

function Picker({ kind, name }: { kind: BackgroundKind; name?: string }) {
  const picker = useBackgroundPicker(kind);
  return (
    <ProfileBackgroundPicker kind={kind} state={picker.state} name={name}
      onChoose={(file) => void picker.choose(file)} onSave={(crop) => void picker.save(crop)}
      onReposition={picker.reposition} onRemove={() => void picker.remove()} onCancel={picker.reset} />
  );
}

/** Edit profile and the signup step (accounts): the private and the public background. */
export default function ProfileBackgroundsEditor({ name }: { name?: string }) {
  return (
    <div className="profile-backgrounds-editor stack" data-component="ProfileBackgroundsEditor">
      <Picker kind="private" name={name} />
      <Picker kind="public" name={name} />
    </div>
  );
}
