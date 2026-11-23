import { demo, personById, saveDemo } from "#lib/demo";
import { canViewPost } from "#lib/circles";
import { avatarSrc, pictureSrc } from "#lib/media";
import { useStore } from "#lib/store";
import GatheringCard from "./GatheringCard";
import Icon from "./Icon";
import "./ProjectDetail.css";

interface Props {
  projectId: string;
  onBack: () => void;
  onOpen: (kind: "profile" | "post" | "event" | "space", id: string) => void;
}

export default function ProjectDetail({ projectId, onBack, onOpen }: Props) {
  useStore();
  const project = demo.projects.find(({ id }) => id === projectId);
  const posts = (project?.postIds ?? []).flatMap((id) => {
    const post = demo.posts.find((item) => item.id === id);
    if (!post) return [];
    const author = personById(post.authorId);
    return canViewPost(post, author, demo.me.id) ? [{ post, author }] : [];
  });
  const events = (project?.eventIds ?? []).flatMap((id) => {
    const event = demo.events.find((item) => item.id === id);
    return event ? [event] : [];
  });
  const space = demo.spaces.find(({ id }) => id === project?.spaceId);

  return (
    <article className="project-detail" data-component="ProjectDetail">
      <button className="back project-breadcrumb" aria-label="Back to Projects" onClick={onBack}>
        <Icon name="memberBack" width={11} height={20} />
        Projects
      </button>
      {project ? (
        <div className="project-detail-content">
          <header className="project-header">
            <img className="project-hero" src={pictureSrc(`project/${project.id}`, project.image)} alt="" />
            <h1>{project.title}</h1>
            <button className="project-follow" aria-pressed={!!project.following} onClick={() => {
              project.following = !project.following;
              saveDemo();
            }}>
              {project.following ? "Following project" : "Follow project"}
            </button>
          </header>
          <p className="project-description">{project.description}</p>
          {space && (
            <button className="project-space" onClick={() => onOpen("space", space.id)}>
              Explore the project’s space
            </button>
          )}
          <section>
            <h2>People making together</h2>
            <div className="project-members">
              {project.memberIds.map((id) => {
                const member = personById(id);
                return (
                  <button key={id} onClick={() => onOpen("profile", id)}>
                    <img src={avatarSrc(member)} alt="" />
                    {member.name}
                  </button>
                );
              })}
            </div>
          </section>
          <section className="project-related">
            <h2>Related posts</h2>
            {posts.map(({ post, author }) => (
              <button key={post.id} className="project-post" onClick={() => onOpen("post", post.id)}>
                <strong>{author.name}</strong>
                <span>{post.text}</span>
              </button>
            ))}
            {!posts.length && <p>No related posts to show yet.</p>}
          </section>
          <section className="project-related">
            <h2>Related events</h2>
            {events.map((event) => (
              <GatheringCard key={event.id} kind="event" item={event} onOpen={() => onOpen("event", event.id)} />
            ))}
            {!events.length && <p>No related events to show yet.</p>}
          </section>
        </div>
      ) : <p className="project-detail-content">This project is no longer in the demo.</p>}
    </article>
  );
}
